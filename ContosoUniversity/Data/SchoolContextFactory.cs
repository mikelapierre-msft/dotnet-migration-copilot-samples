using Microsoft.EntityFrameworkCore;
using System.Configuration;
using System;

namespace ContosoUniversity.Data
{
    public static class SchoolContextFactory
    {
        public static SchoolContext Create()
        {
            var managedIdentity = DatabaseStartupPolicy.IsAzureHost || DatabaseStartupPolicy.UsesManagedIdentity;
            if (managedIdentity && ConfigurationManager.AppSettings["AzureCredentialMode"] != "ManagedIdentity")
                throw new InvalidOperationException("Azure SQL requires explicit system-managed identity; no credential fallback.");
            var connection = SchoolSqlConnection.Create(
                ConfigurationManager.ConnectionStrings["DefaultConnection"]?.ConnectionString, managedIdentity);
            try
            {
                var optionsBuilder = new DbContextOptionsBuilder<SchoolContext>();
                optionsBuilder.UseSqlServer(connection);
                if (managedIdentity) optionsBuilder.AddInterceptors(new SqlManagedIdentityInterceptor());
                return new SchoolContext(optionsBuilder.Options, connection);
            }
            catch
            {
                connection.Dispose();
                throw;
            }
        }
    }
}
