using System.IdentityModel.Tokens.Jwt;
using System.Security.Claims;
using System.Text;
using System.Text.Json;
using Microsoft.IdentityModel.Tokens;

namespace JitsiApp.Services
{
    public class JitsiTokenService
    {
        private readonly IConfiguration _config;
        private readonly ILogger<JitsiTokenService> _log;

        public JitsiTokenService(IConfiguration config, ILogger<JitsiTokenService> log)
        {
            _config = config;
            _log    = log;
        }

        public string GenerateToken(
            string roomName,
            string userId,
            string displayName,
            string? email,
            bool isModerator)
        {
            var secret = _config["Jitsi:JwtSecret"]
                ?? throw new InvalidOperationException("Jitsi:JwtSecret not configured");
            var appId  = _config["Jitsi:AppId"]
                ?? throw new InvalidOperationException("Jitsi:AppId not configured");
            var domain = _config["Jitsi:Domain"]
                ?? "localhost";

            var key   = new SymmetricSecurityKey(Encoding.UTF8.GetBytes(secret));
            var creds = new SigningCredentials(key, SecurityAlgorithms.HmacSha256);

            // Jitsi expects the context claim as a JSON object inside the token.
            // Only include features that the self-hosted stable build actually supports;
            // unknown feature names cause Jitsi to reject the entire token.
            var contextPayload = new
            {
                user = new
                {
                    id        = userId,
                    name      = displayName,
                    email     = email ?? string.Empty,
                    moderator = isModerator
                }
            };

            // Do NOT pass issuer/audience to the constructor — they would be added
            // as duplicate claims on top of the ones below, and Prosody rejects duplicates.
            var claims = new List<Claim>
            {
                new("iss",  appId),
                new("sub",  domain),
                new("aud",  appId),
                new("room", "*"),   // "*" = valid for any room on this server
                new("context", JsonSerializer.Serialize(contextPayload),
                    JsonClaimValueTypes.Json)
            };

            var token = new JwtSecurityToken(
                claims:             claims,
                notBefore:          DateTime.UtcNow.AddSeconds(-30),
                expires:            DateTime.UtcNow.AddHours(3),
                signingCredentials: creds
            );

            var result = new JwtSecurityTokenHandler().WriteToken(token);
            _log.LogDebug("Generated JWT for room={Room} user={User} moderator={Mod}",
                roomName, displayName, isModerator);
            return result;
        }
    }
}
