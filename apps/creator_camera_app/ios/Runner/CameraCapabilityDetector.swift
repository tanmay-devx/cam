import AVFoundation
import Foundation

/// Prepared iOS camera capability detector matching the `camera_engine` contract.
///
/// NOTE: Developed on Fedora Linux. Not yet compiled or verified on macOS/iOS hardware.
final class CameraCapabilityDetector {

    func getCameraCapabilities() -> [String: Any] {
        let discoverySession = AVCaptureDevice.DiscoverySession(
            deviceTypes: [
                .builtInWideAngleCamera,
                .builtInUltraWideCamera,
                .builtInTelephotoCamera,
            ],
            mediaType: .video,
            position: .unspecified
        )

        var hasFront = false
        var hasBack = false
        var cameras: [[String: Any]] = []

        for device in discoverySession.devices {
            let facing: String
            switch device.position {
            case .front:
                facing = "front"
                hasFront = true
            case .back:
                facing = "back"
                hasBack = true
            default:
                facing = "unknown"
            }

            cameras.append([
                "cameraId": device.uniqueID,
                "lensFacing": facing,
                "sensorOrientation": 90,
                "hardwareLevel": "unknown",
                "hasFlash": device.hasFlash,
                "outputSizes": [],
                "fpsRanges": [],
                "capabilities": ["AVFOUNDATION"],
            ])
        }

        let multiCamSupported = AVCaptureMultiCamSession.isMultiCamSupported
        let concurrent: [String: Any] = [
            "isSupported": multiCamSupported,
            "supportsTrueDualCamera": multiCamSupported && hasFront && hasBack,
            "concurrentGroups": [],
            "reason": multiCamSupported ? NSNull() : "AVCaptureMultiCamSession is not supported on this device.",
        ]

        return [
            "backend": "avFoundation",
            "hasFrontCamera": hasFront,
            "hasBackCamera": hasBack,
            "hasExternalCamera": false,
            "cameras": cameras,
            "concurrent": concurrent,
            "supportsLiveCameraFlip": hasFront && hasBack,
            "apiLevel": 0,
            "deviceModel": "iOS Device (unverified on Linux host)",
        ]
    }
}
