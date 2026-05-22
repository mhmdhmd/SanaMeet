using System.ComponentModel.DataAnnotations;

namespace JitsiApp.Models
{
    public class JoinMeetingRequest
    {
        [Required(ErrorMessage = "Room name is required")]
        [MinLength(3, ErrorMessage = "Room name must be at least 3 characters")]
        [MaxLength(64, ErrorMessage = "Room name max 64 characters")]
        public string RoomName { get; set; } = string.Empty;

        [Required(ErrorMessage = "Your name is required")]
        public string DisplayName { get; set; } = string.Empty;

        public string? Email { get; set; }

        public bool IsModerator { get; set; }
    }

    public class RoomViewModel
    {
        public string RoomName    { get; set; } = string.Empty;
        public string DisplayName { get; set; } = string.Empty;
        public string JitsiOrigin { get; set; } = string.Empty; // e.g. https://localhost:8443
        public string JwtToken    { get; set; } = string.Empty;
        public bool   IsModerator { get; set; }
    }

    public class ActiveMeeting
    {
        public string RoomName   { get; set; } = string.Empty;
        public string CreatedBy  { get; set; } = string.Empty;
        public DateTime CreatedAt { get; set; }
        public string InviteLink { get; set; } = string.Empty;
    }
}
