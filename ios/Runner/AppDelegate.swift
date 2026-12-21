import Vision
import CoreImage
import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)
    if let controller = window?.rootViewController as? FlutterViewController {
      registerBikeForeground(controller.binaryMessenger)
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  // Only the subject mask is inferred. The RGB image remains the photograph.
  private var bikeForeground: FlutterMethodChannel?

  private func registerBikeForeground(_ messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: "com.vinabike.erp/bike_foreground", binaryMessenger: messenger)
    bikeForeground = channel
    channel.setMethodCallHandler { call, result in
      guard call.method == "mask", let bytes = call.arguments as? FlutterStandardTypedData,
            #available(macOS 14, iOS 17, *) else {
        result(FlutterMethodNotImplemented)
        return
      }
      DispatchQueue.global(qos: .userInitiated).async {
        let output: Data? = try? autoreleasepool {
          let request = VNGenerateForegroundInstanceMaskRequest()
          let handler = VNImageRequestHandler(data: bytes.data, options: [:])
          try handler.perform([request])
          guard let observation = request.results?.first,
                observation.allInstances.count == 1 else { return nil }
          let pixels = try observation.generateMaskedImage(
            ofInstances: observation.allInstances, from: handler, croppedToInstancesExtent: true)
          return CIContext().pngRepresentation(of: CIImage(cvPixelBuffer: pixels),
            format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
        }
        DispatchQueue.main.async {
          result(output.map { FlutterStandardTypedData(bytes: $0) })
        }
      }
    }
  }
}
