-- mod_token_affiliation_pre.lua
--
-- Two-stage JWT affiliation enforcement:
--
-- Stage 1 — muc-occupant-pre-join (priority -1):
--   Reads the JWT claim and records the correct affiliation ("owner" or
--   "member") in a per-room cache (room._jwt_affiliations).  Also calls
--   room:set_affiliation() early so the *first* presence stanza already
--   carries the right role.
--
-- Stage 2 — muc-pre-set-affiliation (priority 10):
--   Fires inside Prosody's room:set_affiliation() before the change is
--   broadcast to clients.  If Jicofo's AuthenticationRoleManager tries to
--   upgrade a non-moderator to "owner", we return true to cancel the call —
--   preventing the "You're now a moderator" notification from ever reaching
--   the guest's browser.
--
-- Requires mod_token_verification to have already decoded the JWT and
-- populated event.origin.jitsi_meet_context_user (hence priority -1 for
-- the pre-join hook, which runs after token_verification at priority 0).

local is_admin            = require "core.usermanager".is_admin
local is_healthcheck_room = module:require "util".is_healthcheck_room

module:log("info", "token_affiliation_pre loaded (pre-join + pre-set-affiliation guard)")

local function _is_admin(jid)
    return is_admin(jid, module.host)
end

-- ── Helper: derive affiliation string from JWT context_user ──────────────────
local function affiliation_from_context(context_user)
    if not context_user then return "member" end
    if context_user["affiliation"] == "owner"
    or context_user["affiliation"] == "moderator"
    or context_user["affiliation"] == "teacher"
    or context_user["moderator"]   == "true"
    or context_user["moderator"]   == true
    then
        return "owner"
    end
    return "member"
end

-- ── Stage 1: record JWT affiliation and pre-set it before first presence ─────
module:hook("muc-occupant-pre-join", function (event)
    local room   = event.room
    local stanza = event.stanza
    local origin = event.origin

    local user_jid = stanza.attr.from

    -- Skip health-check rooms and server admins
    if is_healthcheck_room(room.jid) or _is_admin(user_jid) then
        return
    end

    -- Skip users without a JWT (should not happen when ENABLE_AUTH=1, but be safe)
    if not origin.auth_token then
        return
    end

    local affiliation = affiliation_from_context(origin.jitsi_meet_context_user)

    -- Strip the resource to get the bare JID for the cache key
    local bare_jid = user_jid:match("^(.-)/") or user_jid

    -- Persist in a per-room table so Stage 2 can look it up later
    room._jwt_affiliations = room._jwt_affiliations or {}
    room._jwt_affiliations[bare_jid] = affiliation

    -- Pre-set the affiliation now so the initial presence stanza is correct
    room:set_affiliation(true, bare_jid, affiliation)

    module:log("debug", "pre-join affiliation for %s → %s", bare_jid, affiliation)
end, -1)  -- priority -1: runs after token_verification (priority 0) has set context_user

-- ── Stage 2: block Jicofo's post-join owner grants for non-moderators ────────
--
-- Jicofo's AuthenticationRoleManager calls set_affiliation("owner") for every
-- JWT-authenticated user after they join.  We intercept this here: if the
-- room cache says the user's JWT entitles them only to "member", we return
-- true (cancels the set_affiliation call in Prosody) so no owner-affiliation
-- stanza is ever sent to the client — and the "You're now a moderator"
-- notification never fires.
module:hook("muc-pre-set-affiliation", function (event)
    -- Only care about attempts to promote someone to owner
    if event.affiliation ~= "owner" then return end

    local room = event.room
    local jid  = event.jid   -- bare real JID of the target user

    -- Skip health-check rooms
    if is_healthcheck_room(room.jid) then return end

    local cache = room._jwt_affiliations
    if not cache then return end   -- no cache yet → don't interfere

    local jwt_affiliation = cache[jid]
    if jwt_affiliation == nil then return end  -- unknown user → don't interfere

    if jwt_affiliation ~= "owner" then
        -- The JWT says this user is NOT a moderator; block the owner grant.
        module:log("debug",
            "muc-pre-set-affiliation: blocking owner grant for %s (JWT → %s)",
            jid, jwt_affiliation)
        return true   -- returning non-nil cancels set_affiliation in Prosody
    end
end, 10)  -- priority 10: run early, before the default handler
