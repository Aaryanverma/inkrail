using Windows.Services.Store;
using Windows.System;

namespace Inkrail.Windows;

internal static class StoreReview
{
    internal static async Task RequestAsync(Form owner)
    {
        if (AppRelease.Current.Store)
        {
            // The Store owns the form and submits it directly. Only its status comes back.
            StoreRateAndReviewStatus status;
            try
            {
                var context = StoreContext.GetDefault();
                WinRT.Interop.InitializeWithWindow.Initialize(context, owner.Handle);
                status = (await context.RequestRateAndReviewAppAsync()).Status;
            }
            catch (OperationCanceledException) { return; }
            catch (Exception)
            {
                // Windows can reject the in-app dialog, e.g. when running elevated.
                status = StoreRateAndReviewStatus.Error;
            }

            if (status is StoreRateAndReviewStatus.Succeeded or StoreRateAndReviewStatus.CanceledByUser) return;
            if (status == StoreRateAndReviewStatus.NetworkError)
                throw new IOException("Microsoft Store couldn’t connect. Check your connection and try again.");
        }

        // Portable copies have no package identity for StoreContext.
        if (owner.IsDisposed || owner.Disposing) return;
        var uri = new Uri("ms-windows-store://review/?ProductId=" + AppRelease.StoreProductId);
        const string unavailable = "Inkrail couldn’t open Microsoft Store. Open the Store and search for Inkrail to leave a review.";
        try
        {
            if (await Launcher.LaunchUriAsync(uri)) return;
        }
        catch (OperationCanceledException) { return; }
        catch (Exception error) { throw new InvalidOperationException(unavailable, error); }
        throw new InvalidOperationException(unavailable);
    }
}
