#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
JITSI_DIR="$ROOT/jitsi-docker"
WEBAPP_DIR="$ROOT/webapp/JitsiApp"
LOGO_PNG="$WEBAPP_DIR/wwwroot/images/logo.png"
WATERMARK_SVG="$JITSI_DIR/custom-config/watermark.svg"
SETTINGS="$WEBAPP_DIR/appsettings.json"
DOCKER=/usr/local/bin/docker

# Ports — 5000/7000 are reserved by macOS AirPlay Receiver; use 5050/5051 instead
HTTP_APP_PORT=5050
HTTPS_APP_PORT=5051

# Shared TLS certificate (used by both Jitsi and ASP.NET)
CERT_DIR="$ROOT/certs"
CERT_KEY="$CERT_DIR/server.key"
CERT_CRT="$CERT_DIR/server.crt"
CERT_PFX="$CERT_DIR/server.pfx"
CERT_PASS="jitsilocal"

echo "=== JitsiMeet Local – Startup ==="

# ── 1. Read PUBLIC_URL from .env and derive the Jitsi origin ─────────────────
JITSI_PUBLIC_URL=$(grep "^PUBLIC_URL=" "$JITSI_DIR/.env" | cut -d'=' -f2 | tr -d '"')
JITSI_ORIGIN=$(echo "$JITSI_PUBLIC_URL" | grep -oE "https?://[^/]+")
LAN_IP=$(echo "$JITSI_ORIGIN" | grep -oE "([0-9]{1,3}\.){3}[0-9]{1,3}" || echo "localhost")

echo ""
echo "▶ Detected network config:"
echo "  LAN IP      : $LAN_IP"
echo "  Jitsi origin: $JITSI_ORIGIN"

# ── 1b. Generate shared self-signed TLS cert (once, or when IP changes) ──────
mkdir -p "$CERT_DIR"

# Read the CN from the existing cert (if any) so we can detect an IP change
EXISTING_CN=""
if [ -f "$CERT_CRT" ]; then
    EXISTING_CN=$(openssl x509 -noout -subject -in "$CERT_CRT" 2>/dev/null \
                  | sed 's/.*CN\s*=\s*//' | tr -d ' \n' || true)
fi

if [ ! -f "$CERT_CRT" ] || [ "$EXISTING_CN" != "$LAN_IP" ]; then
    echo ""
    echo "▶ Generating shared TLS certificate for $LAN_IP ..."
    cat > "$CERT_DIR/openssl.cnf" << SSLEOF
[req]
default_bits       = 2048
prompt             = no
default_md         = sha256
distinguished_name = dn
x509_extensions    = v3_req

[dn]
CN = $LAN_IP

[v3_req]
subjectAltName = @alt_names

[alt_names]
IP.1  = $LAN_IP
IP.2  = 127.0.0.1
DNS.1 = localhost
SSLEOF

    openssl req -x509 -nodes -days 3650 -newkey rsa:2048 \
        -keyout "$CERT_KEY" -out "$CERT_CRT" \
        -config "$CERT_DIR/openssl.cnf" 2>/dev/null

    # PFX for ASP.NET / Kestrel
    openssl pkcs12 -export \
        -in "$CERT_CRT" -inkey "$CERT_KEY" \
        -out "$CERT_PFX" -passout "pass:$CERT_PASS" 2>/dev/null

    echo "  Certificate written to $CERT_DIR"
    echo "  Friends must open https://$LAN_IP:5051 once and accept this cert."
else
    echo "  ✔ TLS certificate already valid for $LAN_IP"
fi

# ── 2. Sync appsettings.json with the detected Jitsi origin ──────────────────
python3 - <<PYEOF
import json
path = "$SETTINGS"
with open(path) as f:
    cfg = json.load(f)
cfg.setdefault("Jitsi", {})["Origin"] = "$JITSI_ORIGIN"
with open(path, "w") as f:
    json.dump(cfg, f, indent=2)
print("  appsettings.json → Jitsi:Origin = $JITSI_ORIGIN")
PYEOF

# ── 3. Generate watermark SVG from logo.png ───────────────────────────────────
mkdir -p "$JITSI_DIR/custom-config"

if [ -f "$LOGO_PNG" ]; then
    echo ""
    echo "▶ Building watermark SVG from logo.png..."
    B64=$(base64 -i "$LOGO_PNG" | tr -d '\n')
    cat > "$WATERMARK_SVG" <<SVG
<svg xmlns="http://www.w3.org/2000/svg"
     xmlns:xlink="http://www.w3.org/1999/xlink"
     viewBox="0 0 120 120" width="120" height="120">
  <image xlink:href="data:image/png;base64,${B64}"
         x="0" y="0" width="120" height="120"/>
</svg>
SVG
    echo "  watermark.svg ready."
else
    echo ""
    echo "  WARNING: $LOGO_PNG not found — Jitsi logo will show instead."
    echo "  Copy your logo.png there and re-run ./start.sh to apply branding."
    echo '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1 1"/>' > "$WATERMARK_SVG"
fi

# ── 4. Kill any leftover process on our app ports ────────────────────────────
echo ""
echo "▶ Checking app ports..."
for PORT in $HTTP_APP_PORT $HTTPS_APP_PORT; do
    # lsof exits 1 when nothing is found — || true prevents set -e from killing the script
    PIDS=$(lsof -nP -iTCP:$PORT -sTCP:LISTEN 2>/dev/null | awk 'NR>1 {print $2}' | sort -u || true)
    if [ -n "$PIDS" ]; then
        echo "  Freeing port $PORT (pid $PIDS)..."
        echo "$PIDS" | xargs kill -9 2>/dev/null || true
        sleep 1
    else
        echo "  Port $PORT is free."
    fi
done

# ── 5. Start Jitsi Docker stack ───────────────────────────────────────────────
echo ""
echo "▶ Starting Jitsi Docker containers..."
cd "$JITSI_DIR"
$DOCKER compose up -d

# ── 6. Wait for web container then patch config.js ────────────────────────────
echo "  Waiting for Jitsi web container..."
for i in $(seq 1 20); do
    if $DOCKER exec jitsi-docker-web-1 test -f /config/config.js 2>/dev/null; then
        break
    fi
    sleep 2
done

if $DOCKER exec jitsi-docker-web-1 test -f /config/config.js 2>/dev/null; then

    # Remove any previous injections so we don't duplicate on restart
    $DOCKER exec jitsi-docker-web-1 sh -c \
        "grep -v -E 'brandingDataUrl|Dynamic bosh|window\.location\.hostname' /config/config.js \
         > /tmp/cfg && mv /tmp/cfg /config/config.js"

    # KEY FIX: override bosh and websocket to use window.location.hostname
    # so the browser always connects back to the same host it loaded Jitsi from
    # (localhost:8443 for you, 172.x.x.x:8443 for LAN friends).
    # This eliminates the "cert not accepted" disconnect.
    $DOCKER exec jitsi-docker-web-1 sh -c "cat >> /config/config.js << 'JSPATCH'
// Dynamic bosh/websocket — derived from browser's actual host at runtime
config.bosh      = 'https://' + window.location.hostname + ':8443/http-bind';
config.websocket = 'wss://'   + window.location.hostname + ':8443/xmpp-websocket';
config.brandingDataUrl = 'https://' + window.location.hostname + ':$HTTPS_APP_PORT/api/branding';
JSPATCH"
    echo "  config.js patched: dynamic bosh/websocket + brandingDataUrl injected."
else
    echo "  WARNING: config.js not ready."
fi

# ── 7. Start ASP.NET ─────────────────────────────────────────────────────────
echo ""
echo "▶ Starting ASP.NET application on ports $HTTP_APP_PORT / $HTTPS_APP_PORT..."
cd "$WEBAPP_DIR"
# --no-launch-profile → ignore launchSettings.json, use only --urls below
# The shared self-signed PFX is passed via env vars so Kestrel uses it for HTTPS.
ASPNETCORE_ENVIRONMENT=Development \
ASPNETCORE_Kestrel__Certificates__Default__Path="$CERT_PFX" \
ASPNETCORE_Kestrel__Certificates__Default__Password="$CERT_PASS" \
dotnet run --no-launch-profile \
    --urls "http://0.0.0.0:$HTTP_APP_PORT;https://0.0.0.0:$HTTPS_APP_PORT" &
DOTNET_PID=$!

echo ""
echo "======================================================"
echo "  Your app (you)    : http://localhost:$HTTP_APP_PORT"
echo "  Your app (friends): https://$LAN_IP:$HTTPS_APP_PORT"
echo "  Jitsi server      : https://$LAN_IP:8443"
echo "======================================================"
echo ""
echo "  ⚠  Friends need to accept the self-signed certificate ONCE:"
echo "     Step 1 → open https://$LAN_IP:8443   → Advanced → Proceed"
echo "     Step 2 → open https://$LAN_IP:$HTTPS_APP_PORT → Advanced → Proceed"
echo "     After both steps they can join meetings and use camera/mic."
echo ""
echo "Press Ctrl+C to stop everything."

# ── 8. Cleanup on exit ────────────────────────────────────────────────────────
cleanup() {
    echo ""
    echo "Stopping ASP.NET app..."
    kill $DOTNET_PID 2>/dev/null || true
    echo "Stopping Jitsi containers..."
    cd "$JITSI_DIR"
    $DOCKER compose down
    echo "Done."
}
trap cleanup EXIT INT TERM

wait $DOTNET_PID
