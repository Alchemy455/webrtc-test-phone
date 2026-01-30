#!/bin/bash
#
# Deploy WebRTC configuration to FreePBX server
# Creates WSS transport and WebRTC extensions 2001/2002
#
# Usage: ./deploy_webrtc.sh <pbx_host> <user> <password>
#
# This script configures:
# - SSL certificate for WSS
# - HTTP server to bind externally (not just localhost)
# - WSS transport on port 8089
# - WebRTC PJSIP endpoints (2001, 2002)
# - Dialplan routing for extension-to-extension calls
# - Transcription hooks
#

set -e

PBX_HOST="${1:-10.0.0.82}"
PBX_USER="${2:-mbarker}"
PBX_PASS="${3:-\$boating1}"

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"

echo "=== WebRTC Configuration Deployment ==="
echo "Target: $PBX_USER@$PBX_HOST"
echo ""

# Escape password for sudo
ESCAPED_PASS="${PBX_PASS//\$/\\\$}"

# Function to run remote commands with sudo
run_sudo() {
    sshpass -p "$PBX_PASS" ssh -o StrictHostKeyChecking=no "$PBX_USER@$PBX_HOST" \
        "echo \"$ESCAPED_PASS\" | sudo -S $1 2>/dev/null"
}

# Function to copy file to remote
copy_file() {
    local src="$1"
    local dest="$2"
    sshpass -p "$PBX_PASS" scp -o StrictHostKeyChecking=no "$src" "$PBX_USER@$PBX_HOST:/tmp/$(basename $dest)"
    run_sudo "mv /tmp/$(basename $dest) $dest"
    run_sudo "chown asterisk:asterisk $dest"
}

echo "Step 1: Generating Asterisk SSL certificate..."
run_sudo "mkdir -p /etc/asterisk/keys"
run_sudo "openssl req -x509 -newkey rsa:4096 \
    -keyout /etc/asterisk/keys/asterisk.key \
    -out /etc/asterisk/keys/asterisk.crt \
    -days 365 -nodes \
    -subj '/CN=$PBX_HOST' 2>/dev/null"
run_sudo "chown asterisk:asterisk /etc/asterisk/keys/*"
run_sudo "chmod 600 /etc/asterisk/keys/asterisk.key"
echo "  SSL certificate created"

echo ""
echo "Step 2: Configuring HTTP server for external WSS access..."
# FreePBX defaults to binding HTTP/WSS to localhost only.
# This override allows external WebRTC connections.
cat > /tmp/http_custom.conf << 'EOF'
; Custom HTTP settings for WebRTC
; Override FreePBX defaults to allow external WSS connections
; Without this, WSS binds to 127.0.0.1 and external browsers can't connect

[general](+)
bindaddr=0.0.0.0
tlsbindaddr=0.0.0.0:8089
tlscertfile=/etc/asterisk/keys/asterisk.crt
tlsprivatekey=/etc/asterisk/keys/asterisk.key
EOF

copy_file /tmp/http_custom.conf /etc/asterisk/http_custom.conf
echo "  HTTP server configured for external access"

echo ""
echo "Step 3: Creating WSS transport configuration..."
cat > /tmp/pjsip.transports_custom.conf << 'EOF'
;
; WebRTC WSS Transport for test phones
; Created by deploy_webrtc.sh
;

[transport-wss]
type=transport
protocol=wss
bind=0.0.0.0:8089
cert_file=/etc/asterisk/keys/asterisk.crt
priv_key_file=/etc/asterisk/keys/asterisk.key
EOF

copy_file /tmp/pjsip.transports_custom.conf /etc/asterisk/pjsip.transports_custom.conf
echo "  WSS transport configured on port 8089"

echo ""
echo "Step 4: Creating WebRTC extensions 2001 and 2002..."
# Create fresh endpoint config for WebRTC-only server
cat > /tmp/pjsip.endpoint_custom_post.conf << 'EOF'
;
; WebRTC test extensions (2001, 2002)
; Created by deploy_webrtc.sh
;

; Extension 2001
[2001]
type=endpoint
transport=transport-wss
context=from-internal
disallow=all
allow=opus
allow=ulaw
webrtc=yes
dtls_auto_generate_cert=yes
direct_media=no
aors=2001
auth=2001-auth
callerid="WebRTC 2001" <2001>

[2001-auth]
type=auth
auth_type=userpass
username=2001
password=webrtc2001pass

[2001]
type=aor
max_contacts=5
remove_existing=yes

; Extension 2002
[2002]
type=endpoint
transport=transport-wss
context=from-internal
disallow=all
allow=opus
allow=ulaw
webrtc=yes
dtls_auto_generate_cert=yes
direct_media=no
aors=2002
auth=2002-auth
callerid="WebRTC 2002" <2002>

[2002-auth]
type=auth
auth_type=userpass
username=2002
password=webrtc2002pass

[2002]
type=aor
max_contacts=5
remove_existing=yes
EOF

copy_file /tmp/pjsip.endpoint_custom_post.conf /etc/asterisk/pjsip.endpoint_custom_post.conf
echo "  Extensions 2001 and 2002 created"

echo ""
echo "Step 5: Creating dialplan for extension routing..."
# IMPORTANT: FreePBX uses from-internal-noxfer-custom for custom routing
# (not from-internal-custom as you might expect)
cat > /tmp/extensions_custom.conf << 'EOF'
; Custom dialplan for Call Transcription Project
; WebRTC test extensions on Dev2 (2001/2002)
;
; IMPORTANT: Must use from-internal-noxfer-custom context
; FreePBX includes this context in from-internal-noxfer, which is
; included in from-internal. Using from-internal-custom doesn't work.

; Route calls TO WebRTC extensions
[from-internal-noxfer-custom]
exten => 2001,1,NoOp(Calling WebRTC extension 2001)
same => n,Dial(PJSIP/2001,30,tT)
same => n,Hangup()

exten => 2002,1,NoOp(Calling WebRTC extension 2002)
same => n,Dial(PJSIP/2002,30,tT)
same => n,Hangup()

; Transcription hook for calls to WebRTC extensions
[macro-dialout-one-predial-hook]
exten => s,1,NoOp(Transcription hook: Caller ${CALLERID(num)} to ${EXTTOCALL})
same => n,GotoIf($["${EXTTOCALL}" = "2001"]?transcribe)
same => n,GotoIf($["${EXTTOCALL}" = "2002"]?transcribe)
same => n,Return()
same => n(transcribe),NoOp(Entering Stasis for transcription: ${UNIQUEID})
same => n,Stasis(call-transcribe,${CALLERID(num)},${EXTTOCALL},${UNIQUEID})
same => n,Return()
EOF

copy_file /tmp/extensions_custom.conf /etc/asterisk/extensions_custom.conf
echo "  Dialplan created with routing and transcription hooks"

echo ""
echo "Step 6: Opening firewall port 8089..."
run_sudo "firewall-cmd --permanent --add-port=8089/tcp 2>/dev/null || true"
run_sudo "firewall-cmd --reload 2>/dev/null || true"
echo "  Firewall updated"

echo ""
echo "Step 7: Reloading Asterisk..."
run_sudo "fwconsole reload"
echo "  Asterisk reloaded"

echo ""
echo "Step 8: Verifying configuration..."
# Check WSS is bound externally
WSS_BIND=$(sshpass -p "$PBX_PASS" ssh -o StrictHostKeyChecking=no "$PBX_USER@$PBX_HOST" \
    "echo \"$ESCAPED_PASS\" | sudo -S netstat -tlnp 2>/dev/null | grep 8089 | awk '{print \$4}'" || echo "unknown")
echo "  WSS binding: $WSS_BIND"

if [[ "$WSS_BIND" == *"0.0.0.0"* ]]; then
    echo "  [OK] WSS is bound to all interfaces"
else
    echo "  [WARNING] WSS may not be externally accessible"
fi

echo ""
echo "=== Deployment Complete ==="
echo ""
echo "WebRTC Extensions:"
echo "  Extension 2001: password 'webrtc2001pass'"
echo "  Extension 2002: password 'webrtc2002pass'"
echo ""
echo "FreePBX WSS URL: wss://$PBX_HOST:8089/ws"
echo ""
echo "IMPORTANT - Before using the phone:"
echo "  1. Open https://$PBX_HOST:8089 in your browser"
echo "  2. Accept the certificate warning"
echo "  3. Then use the WebRTC phone"
echo ""
echo "To test:"
echo "  1. Run: python3 -m http.server 8080"
echo "  2. Open http://localhost:8080 in your browser"
echo "  3. Enter extension 2001 and password webrtc2001pass"
echo "  4. Click Register"
echo ""

# Cleanup temp files
rm -f /tmp/http_custom.conf /tmp/pjsip.transports_custom.conf \
      /tmp/pjsip.endpoint_custom_post.conf /tmp/extensions_custom.conf \
      2>/dev/null || true
