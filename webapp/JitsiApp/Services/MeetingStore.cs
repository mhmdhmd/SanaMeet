using JitsiApp.Models;

namespace JitsiApp.Services
{
    // In-memory store so you can see active meetings on the home page.
    // Replace with a database in production.
    public class MeetingStore
    {
        private readonly Dictionary<string, ActiveMeeting> _meetings = new();
        private readonly Lock _lock = new();

        public void AddOrRefresh(ActiveMeeting meeting)
        {
            lock (_lock)
                _meetings[meeting.RoomName] = meeting;
        }

        public IReadOnlyList<ActiveMeeting> GetAll()
        {
            lock (_lock)
                return _meetings.Values
                    .OrderByDescending(m => m.CreatedAt)
                    .ToList();
        }

        public void Remove(string roomName)
        {
            lock (_lock)
                _meetings.Remove(roomName);
        }
    }
}
