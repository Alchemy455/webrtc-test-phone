# WebRTC Test Phone

Browser-based WebRTC softphone for testing the call transcription system without physical VoIP phones.

## Quick Start

### 1. Deploy FreePBX Configuration (one-time setup)

```bash
./deploy_webrtc.sh 10.0.0.82 mbarker '$boating1'
```

This creates:
- WSS transport on port 8089 (externally accessible)
- HTTP server binding to 0.0.0.0 for external WSS
- WebRTC extensions 2001 and 2002
- Dialplan routing for extension-to-extension calls

### 2. Run Local Server

```bash
python3 -m http.server 8080
```

Or for HTTPS (if needed):
```bash
python3 serve.py
```

### 3. Accept the Server Certificate (Required)

**Before registering**, you must accept the FreePBX self-signed certificate:

1. Open a new browser tab
2. Go to: **https://10.0.0.82:8089**
3. Click **Advanced** → **Proceed to 10.0.0.82 (unsafe)**
4. You'll see a blank page or "Upgrade Required" - this is normal
5. Close that tab

### 4. Open the Phone

Go to: **http://localhost:8080**

### 5. Register

| Field | Value |
|-------|-------|
| Server | `wss://10.0.0.82:8089/ws` (pre-filled) |
| Extension | `2001` |
| Password | `webrtc2001pass` |

Click **Register** - status should show "Registered" (green).

### 6. Make Test Calls

1. Open a **second browser tab** to http://localhost:8080
2. Register as `2002` / `webrtc2002pass`
3. In the first tab, dial `2002` and click Call
4. Answer in the second tab when it rings
5. Verify two-way audio

### 7. View Transcription

Open: **http://10.0.0.82:8765?ext=2001**

## Files

| File | Purpose |
|------|---------|
| `index.html` | WebRTC phone UI |
| `sip.min.js` | SIP.js library v0.15.11 (local copy) |
| `serve.py` | HTTPS server for local testing |
| `deploy_webrtc.sh` | Deploy Asterisk config to FreePBX |
| `certs/` | Self-signed certificates for serve.py |

## Extension Credentials

| Extension | Password |
|-----------|----------|
| 2001 | webrtc2001pass |
| 2002 | webrtc2002pass |

## Troubleshooting

### Phone hangs at "Connecting..."

**Most likely cause:** Browser hasn't accepted the server's SSL certificate.

Fix: Visit https://10.0.0.82:8089 directly and accept the certificate warning.

### "SIP not defined" error

The SIP.js library isn't loading. Verify `sip.min.js` exists in the same directory as `index.html`.

### Registration failed

1. Check FreePBX is reachable: `ping 10.0.0.82`
2. Verify WSS port is open: `nc -zv 10.0.0.82 8089`
3. Check port is bound externally (not just localhost):
   ```bash
   ssh mbarker@10.0.0.82 "sudo netstat -tlnp | grep 8089"
   # Should show 0.0.0.0:8089, NOT 127.0.0.1:8089
   ```

### Calls don't connect (other extension doesn't ring)

Check the dialplan routes calls correctly:
```bash
ssh mbarker@10.0.0.82 "sudo asterisk -rx 'dialplan show 2001@from-internal-noxfer-custom'"
```
Should show `Dial(PJSIP/2001,30,tT)`.

### No audio

- Allow microphone access when browser prompts
- Check browser console (F12) for errors
- Both parties must have microphone permission granted

## Architecture

```
Browser (localhost:8080)
    │
    │ 1. Accept cert at https://10.0.0.82:8089
    │ 2. WSS signaling (wss://10.0.0.82:8089/ws)
    │ 3. SRTP/DTLS audio (direct peer-to-peer or via Asterisk)
    ▼
FreePBX/Asterisk (10.0.0.82)
    │
    │ ARI events + RTP snoop
    ▼
Transcription Service (:8765)
```

## Asterisk Configuration Details

The deploy script creates these config files on the FreePBX server:

| File | Purpose |
|------|---------|
| `/etc/asterisk/http_custom.conf` | Binds HTTP/WSS to 0.0.0.0 (external access) |
| `/etc/asterisk/pjsip.transports_custom.conf` | WSS transport on port 8089 |
| `/etc/asterisk/pjsip.endpoint_custom_post.conf` | WebRTC endpoints 2001/2002 |
| `/etc/asterisk/extensions_custom.conf` | Dialplan routing + transcription hooks |

### Key Configuration: http_custom.conf

FreePBX defaults to binding HTTP/WSS to localhost only. This file overrides that:
```ini
[general](+)
bindaddr=0.0.0.0
tlsbindaddr=0.0.0.0:8089
```

### Key Configuration: Dialplan Context

FreePBX uses `from-internal-noxfer-custom` for custom extension routing (not `from-internal-custom`).

## Current Deployment

**Deployed to:** Dev2 (10.0.0.82) on January 30, 2026

Configuration on Dev2:
- WSS transport on port 8089 (bound to 0.0.0.0)
- Extensions 2001, 2002 with WebRTC settings
- Dialplan in `from-internal-noxfer-custom` context
- Transcription service at /opt/transcription/

## Relationship to Main Project

This tool is **completely separate** from the call-transcription repo:

| This Tool | Main Project |
|-----------|--------------|
| `/home/mbarker/webrtc-test-phone/` | `/home/mbarker/call-transcription/` |
| Test infrastructure | Production code |
| Extensions 2001/2002 | Extensions 1001/1002 |
| Deployed to Dev2 | Deployed to Dev1 |

## Technical Notes

- **SIP.js version:** 0.15.11 (local copy, not CDN)
  - Newer versions (0.21.x) require bundling and have different API
  - v0.15.11 has browser-ready build with global `SIP` object
- **WebRTC extensions** are PJSIP endpoints with `webrtc=yes`
- **Audio codec:** Opus preferred, ulaw fallback
- **Certificate:** Self-signed, must be accepted manually in browser
