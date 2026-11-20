/**
 * Privacy router: decides where a request may run.
 *
 * This is the core idea of Lucido Lens. Firebase AI Logic can run the same
 * request on Gemini Nano (on device) or on Gemini in the cloud. We do not let
 * the SDK silently fall back to the cloud unless the user picked that policy.
 * Pure function, no browser APIs, so it is unit tested in tests/router.test.ts.
 */

/** What the user chose in settings. */
export type PrivacyPolicy =
  /** Never send anything off the device. */
  | 'device-only'
  /** Default. Use the device; ask before each cloud request (or remember "always"). */
  | 'ask'
  /** Let Firebase AI Logic pick (PREFER_ON_DEVICE): device when ready, cloud otherwise. */
  | 'auto';

/**
 * On-device model state for this exact request shape (languages, image or not),
 * as reported by Chrome's Prompt API `LanguageModel.availability()`.
 * 'no-api' means the browser has no Prompt API at all.
 */
export type DeviceStatus = 'available' | 'downloadable' | 'downloading' | 'unavailable' | 'no-api';

export interface RouteInput {
  policy: PrivacyPolicy;
  device: DeviceStatus;
  /** User previously chose "Always allow cloud" while in 'ask' policy. */
  cloudAlwaysAllowed: boolean;
  /** The on-device attempt for this request already failed (runtime error). */
  deviceFailed?: boolean;
}

export type Route =
  | { kind: 'device' }
  /** Hand the decision to the SDK: PREFER_ON_DEVICE. */
  | { kind: 'hybrid-auto' }
  | { kind: 'cloud' }
  | { kind: 'ask-consent'; reason: ConsentReason; canDownload: boolean }
  | { kind: 'needs-download' }
  | { kind: 'blocked'; reason: ConsentReason };

export type ConsentReason = 'no-api' | 'unavailable' | 'not-downloaded' | 'device-failed';

export function reasonFor(device: DeviceStatus, deviceFailed?: boolean): ConsentReason {
  if (deviceFailed) return 'device-failed';
  if (device === 'no-api') return 'no-api';
  if (device === 'downloadable' || device === 'downloading') return 'not-downloaded';
  return 'unavailable';
}

export function decideRoute(input: RouteInput): Route {
  const { policy, device, cloudAlwaysAllowed, deviceFailed } = input;
  const deviceReady = device === 'available' && !deviceFailed;
  const canDownload = (device === 'downloadable' || device === 'downloading') && !deviceFailed;

  if (policy === 'auto') {
    // The SDK checks availability again and falls back to the cloud by itself.
    // If the device already failed for this request, go straight to the cloud.
    return deviceFailed ? { kind: 'cloud' } : { kind: 'hybrid-auto' };
  }

  if (deviceReady) return { kind: 'device' };

  if (policy === 'device-only') {
    return canDownload ? { kind: 'needs-download' } : { kind: 'blocked', reason: reasonFor(device, deviceFailed) };
  }

  // policy === 'ask'
  if (cloudAlwaysAllowed) return { kind: 'cloud' };
  return { kind: 'ask-consent', reason: reasonFor(device, deviceFailed), canDownload };
}
