using JitsiApp.Models;
using JitsiApp.Services;
using Microsoft.AspNetCore.Mvc;

namespace JitsiApp.Controllers
{
    public class MeetingController : Controller
    {
        private readonly JitsiTokenService _tokens;
        private readonly MeetingStore _store;
        private readonly IConfiguration _config;
        private readonly ILogger<MeetingController> _log;

        public MeetingController(
            JitsiTokenService tokens,
            MeetingStore store,
            IConfiguration config,
            ILogger<MeetingController> log)
        {
            _tokens = tokens;
            _store  = store;
            _config = config;
            _log    = log;
        }

        // GET /  (home page with meeting list)
        [HttpGet("/")]
        [HttpGet("/Meeting")]
        public IActionResult Index()
        {
            ViewBag.Meetings    = _store.GetAll();
            ViewBag.IsLocalhost = IsLocalRequest();
            return View();
        }

        // POST /Meeting/Join
        [HttpPost("/Meeting/Join")]
        [ValidateAntiForgeryToken]
        public IActionResult Join(JoinMeetingRequest req)
        {
            if (!ModelState.IsValid)
            {
                ViewBag.Meetings = _store.GetAll();
                return View("Index", req);
            }

            var roomName = SanitizeRoom(req.RoomName);
            var userId   = Guid.NewGuid().ToString("N")[..8];

            // Build the Jitsi origin from the browser's request host so the correct
            // cert is used: localhost users → https://localhost:8443,
            // LAN users → https://172.x.x.x:8443 (same cert they accepted in step 1).
            var jitsiPort = _config["Jitsi:Port"] ?? "8443";
            var requestHost = Request.Host.Host;       // "localhost" or "172.x.x.x"
            var origin = $"https://{requestHost}:{jitsiPort}";

            // Only the local host can join as moderator — LAN guests cannot
            // set this flag even if they tamper with the form.
            var isModerator = req.IsModerator && IsLocalRequest();

            var jwt = _tokens.GenerateToken(
                roomName:    roomName,
                userId:      userId,
                displayName: req.DisplayName,
                email:       req.Email,
                isModerator: isModerator);

            _store.AddOrRefresh(new ActiveMeeting
            {
                RoomName   = roomName,
                CreatedBy  = req.DisplayName,
                CreatedAt  = DateTime.UtcNow,
                InviteLink = $"{origin}/{roomName}"
            });

            var vm = new RoomViewModel
            {
                RoomName    = roomName,
                DisplayName = req.DisplayName,
                JitsiOrigin = origin,
                JwtToken    = jwt,
                IsModerator = isModerator
            };

            return View("Room", vm);
        }

        // GET /Meeting/Join/{room}  — invite link handler
        [HttpGet("/Meeting/Join/{room}")]
        public IActionResult JoinByLink(string room)
        {
            ViewBag.PrefilledRoom = SanitizeRoom(room);
            ViewBag.Meetings      = _store.GetAll();
            ViewBag.IsLocalhost   = IsLocalRequest();
            return View("Index");
        }

        // POST /Meeting/Leave  — called by JS when user hangs up
        [HttpPost("/Meeting/Leave")]
        public IActionResult Leave([FromForm] string roomName)
        {
            _log.LogInformation("User left room {Room}", roomName);
            return Ok();
        }

        // GET /api/branding
        // Jitsi's React app fetches this URL (set via BRANDING_DATA_URL in Docker .env).
        // logoImageUrl  → replaces the watermark/logo image inside the call
        // logoClickUrl  → where clicking the logo navigates (replaces the jitsi.org link)
        [HttpGet("/api/branding")]
        public IActionResult Branding()
        {
            var appUrl = $"{Request.Scheme}://{Request.Host}";
            return Json(new
            {
                logoImageUrl = $"{appUrl}/images/logo.png",
                logoClickUrl = appUrl
            });
        }

        /// <summary>Returns true only when the request comes from the local machine.</summary>
        private bool IsLocalRequest()
        {
            var host = Request.Host.Host;
            return host == "localhost" || host == "127.0.0.1";
        }

        private static string SanitizeRoom(string raw) =>
            raw.Trim().ToLower()
               .Replace(" ", "-")
               .Replace("/", "")
               .Replace("?", "")
               .Replace("#", "");
    }
}
