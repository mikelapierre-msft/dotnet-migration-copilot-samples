using System;
using System.IO;
using System.Threading;
using System.Threading.Tasks;
using Azure;
using Azure.Storage;
using Azure.Storage.Blobs;
using Azure.Storage.Blobs.Models;

namespace ContosoUniversity.Services
{
    public interface ITeachingMaterialStore
    {
        Task UploadAsync(string reference, Stream content, CancellationToken cancellationToken);
        Task<Stream> OpenReadAsync(string reference, CancellationToken cancellationToken);
        Task DeleteAsync(string reference, CancellationToken cancellationToken);
    }

    public sealed class BlobTeachingMaterialStore : ITeachingMaterialStore
    {
        private readonly BlobContainerClient container;
        public BlobTeachingMaterialStore(BlobContainerClient container)
        {
            this.container = container ?? throw new ArgumentNullException(nameof(container));
        }
        public static ITeachingMaterialStore FromAppSettings()
        {
            var config = AzureClientConfiguration.FromAppSettings();
            var options = new BlobClientOptions();
            options.Retry.MaxRetries = 2;
            options.Retry.NetworkTimeout = TimeSpan.FromSeconds(15);
            var service = new BlobServiceClient(config.StorageServiceUri, config.CreateCredential(), options);
            // Container is pre-created and private. Never create it or change access/RBAC.
            return new BlobTeachingMaterialStore(service.GetBlobContainerClient(config.StorageContainerName));
        }
        public async Task UploadAsync(string reference, Stream content, CancellationToken cancellationToken)
        {
            cancellationToken.ThrowIfCancellationRequested();
            var blob = container.GetBlobClient(TeachingMaterialReference.BlobKey(reference));
            await blob.UploadAsync(content, new BlobUploadOptions
            {
                Conditions = new BlobRequestConditions { IfNoneMatch = ETag.All },
                HttpHeaders = new BlobHttpHeaders { ContentType = TeachingMaterialReference.ContentType(reference) },
                TransferOptions = new StorageTransferOptions
                {
                    MaximumConcurrency = 1, InitialTransferSize = 1024 * 1024, MaximumTransferSize = 1024 * 1024
                }
            }, cancellationToken).ConfigureAwait(false);
        }
        public async Task<Stream> OpenReadAsync(string reference, CancellationToken cancellationToken)
        {
            cancellationToken.ThrowIfCancellationRequested();
            var blob = container.GetBlobClient(TeachingMaterialReference.BlobKey(reference));
            try
            {
                var response = await blob.DownloadStreamingAsync(cancellationToken: cancellationToken).ConfigureAwait(false);
                if (response.Value.Details.ContentLength > TeachingMaterialReference.MaximumBytes)
                {
                    response.Value.Content.Dispose();
                    throw new TeachingMaterialException("The stored image exceeds the teaching-material size limit.");
                }
                // Enforce actual streamed read length too; MVC owns/disposes the response stream.
                return new TeachingMaterialReadStream(response.Value.Content, TeachingMaterialReference.MaximumBytes, leaveOpen: false);
            }
            catch (RequestFailedException ex) when (ex.Status == 404)
            {
                return null;
            }
        }
        public async Task DeleteAsync(string reference, CancellationToken cancellationToken)
        {
            cancellationToken.ThrowIfCancellationRequested();
            await container.GetBlobClient(TeachingMaterialReference.BlobKey(reference))
                .DeleteIfExistsAsync(DeleteSnapshotsOption.IncludeSnapshots, cancellationToken: cancellationToken).ConfigureAwait(false);
        }
    }
}
