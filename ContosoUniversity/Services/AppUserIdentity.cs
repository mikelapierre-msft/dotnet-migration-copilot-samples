using System.Security.Claims;
using System.Security.Principal;

namespace ContosoUniversity.Services
{
    public static class AppUserIdentity
    {
        public const string AdminRole = "Admin";

        public static string DisplayName(IPrincipal principal)
        {
            if (principal?.Identity?.IsAuthenticated != true) return "System";

            var claims = principal as ClaimsPrincipal;
            var name = claims?.FindFirst("preferred_username")?.Value
                ?? claims?.FindFirst(ClaimTypes.Upn)?.Value
                ?? principal.Identity.Name;
            var identifier = claims?.FindFirst("http://schemas.microsoft.com/identity/claims/objectidentifier")?.Value
                ?? claims?.FindFirst("oid")?.Value
                ?? claims?.FindFirst(ClaimTypes.NameIdentifier)?.Value;
            if (string.IsNullOrWhiteSpace(name) || name.Length > 100)
                name = identifier ?? name;
            if (string.IsNullOrWhiteSpace(name)) return "Authenticated user";
            return name.Length <= 100 ? name : name.Substring(0, 100);
        }
    }
}
