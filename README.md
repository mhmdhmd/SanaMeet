# JitsiMeet – Self-Hosted Local Setup

Self-hosted Jitsi Meet (Docker) + ASP.NET Core MVC front-end with JWT auth.

## Prerequisites

| Tool | Check |
|---|---|
| Docker Desktop | `docker --version` |
| .NET 10 SDK | `dotnet --version` |

## Quick Start

```bash
cd /Users/hmd/Documents/jitsi-app
./start.sh
```

Then open **https://localhost:5001** in your browser.

> The first time you visit Jitsi (https://localhost:8443), your browser will warn
> about a self-signed certificate. Click **Advanced → Proceed** to accept it.
> You must do this in the same browser session before joining a meeting.

## Directory Layout

```
jitsi-app/
├── jitsi-docker/
│   ├── docker-compose.yml      # Jitsi stack (web, prosody, jicofo, jvb)
│   └── .env                    # All Jitsi configuration & secrets
├── webapp/JitsiApp/
│   ├── Controllers/
│   │   └── MeetingController.cs
│   ├── Models/MeetingModels.cs
│   ├── Services/
│   │   ├── JitsiTokenService.cs   # JWT generation
│   │   └── MeetingStore.cs        # In-memory room list
│   ├── Views/Meeting/
│   │   ├── Index.cshtml           # Home / create room
│   │   └── Room.cshtml            # Full-screen video call
│   ├── appsettings.json
│   └── Program.cs
├── start.sh   # Start everything
└── stop.sh    # Stop Docker containers
```

## How to Invite a Friend (same network)

1. Find your LAN IP: `ipconfig getifaddr en0`
2. Edit `jitsi-docker/.env`: change `PUBLIC_URL=https://<YOUR_LAN_IP>:8443`
3. Edit `webapp/JitsiApp/appsettings.json`: change `"Origin": "https://<YOUR_LAN_IP>:8443"`
4. Restart with `./start.sh`
5. Friend opens `http://<YOUR_LAN_IP>:5000` in their browser

## Changing the JWT Secret

Edit **both** files and keep them in sync:

- `jitsi-docker/.env` → `JWT_APP_SECRET=...`
- `webapp/JitsiApp/appsettings.json` → `"JwtSecret": "..."`

Then restart everything.

## Ports Used

| Port | Service |
|---|---|
| 5001 / 5000 | ASP.NET app (HTTPS / HTTP) |
| 8443 | Jitsi HTTPS |
| 8000 | Jitsi HTTP (redirects to 8443) |
| 10000/udp | WebRTC media (JVB) |
# SanaMeet
