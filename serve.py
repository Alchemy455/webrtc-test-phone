#!/usr/bin/env python3
"""
Simple HTTPS server for WebRTC test phone.
Browsers require HTTPS for microphone access (except localhost).

Usage:
    python3 serve.py [port]

Default port: 8443
"""

import http.server
import ssl
import sys
import os

PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 8443
CERT_DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'certs')
CERT_FILE = os.path.join(CERT_DIR, 'server.crt')
KEY_FILE = os.path.join(CERT_DIR, 'server.key')

# Change to script directory to serve files from there
os.chdir(os.path.dirname(os.path.abspath(__file__)))

class QuietHandler(http.server.SimpleHTTPRequestHandler):
    """HTTP handler that suppresses verbose logging."""
    def log_message(self, format, *args):
        # Only log non-200 responses
        if len(args) >= 2 and '200' not in str(args[1]):
            super().log_message(format, *args)

def main():
    # Check if certs exist
    if not os.path.exists(CERT_FILE) or not os.path.exists(KEY_FILE):
        print(f"Certificate files not found in {CERT_DIR}/")
        print("Generate them with:")
        print(f"  openssl req -x509 -newkey rsa:4096 -keyout {KEY_FILE} \\")
        print(f"    -out {CERT_FILE} -days 365 -nodes -subj '/CN=localhost'")
        sys.exit(1)

    # Create HTTPS server
    server = http.server.HTTPServer(('0.0.0.0', PORT), QuietHandler)

    ssl_context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    ssl_context.load_cert_chain(CERT_FILE, KEY_FILE)
    server.socket = ssl_context.wrap_socket(server.socket, server_side=True)

    print(f"WebRTC Test Phone Server")
    print(f"========================")
    print(f"HTTPS server running on port {PORT}")
    print(f"")
    print(f"Open in browser:")
    print(f"  https://localhost:{PORT}")
    print(f"")
    print(f"Note: Accept the self-signed certificate warning in your browser.")
    print(f"Press Ctrl+C to stop.")
    print()

    try:
        server.serve_forever()
    except KeyboardInterrupt:
        print("\nShutting down...")
        server.shutdown()

if __name__ == '__main__':
    main()
