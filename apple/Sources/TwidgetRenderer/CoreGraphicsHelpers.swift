import CoreGraphics
import Foundation
import IOSurface

extension CGColorSpace {
    /// sRGB is built into Core Graphics; the device space stands in for it, so no caller needs a way out.
    static let widgetSRGB = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
}

/// Layer contents of another kind give nil: `as?` does not look at the type of a Core Foundation object.
func cgImage(_ contents: Any?) -> CGImage? {
    guard let object = contents.map({ $0 as AnyObject }), CFGetTypeID(object) == CGImage.typeID else {
        return nil
    }
    return unsafe unsafeDowncast(object, to: CGImage.self)
}

func ioSurface(_ contents: Any?) -> IOSurfaceRef? {
    guard let object = contents.map({ $0 as AnyObject }), CFGetTypeID(object) == IOSurfaceGetTypeID() else {
        return nil
    }
    return unsafe unsafeDowncast(object, to: IOSurfaceRef.self)
}
