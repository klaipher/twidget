import CoreFoundation

// `Int32(x)` ends the app when a floating-point x is NaN, infinite or does not fit. These conversions do not: NaN gives 0, a
// value outside the type gives the nearest one the type has. Inside the range the result is the same as `Int32(x)`. For integers
// use the standard `init(clamping:)`.

extension Int {
    init(saturating value: Double) {
        self = value >= 0x1p63 ? .max : value <= -0x1p63 ? .min : value.isNaN ? 0 : Int(value)
    }

    init(saturating value: Float) {
        self.init(saturating: Double(value))
    }

    init(saturating value: CGFloat) {
        self.init(saturating: Double(value))
    }
}

extension Int64 {
    init(saturating value: Double) {
        self = value >= 0x1p63 ? .max : value <= -0x1p63 ? .min : value.isNaN ? 0 : Int64(value)
    }

    init(saturating value: Float) {
        self.init(saturating: Double(value))
    }

    init(saturating value: CGFloat) {
        self.init(saturating: Double(value))
    }
}

extension Int32 {
    init(saturating value: Double) {
        self = value >= 0x1p31 ? .max : value <= -0x1p31 ? .min : value.isNaN ? 0 : Int32(value)
    }

    init(saturating value: Float) {
        self.init(saturating: Double(value))
    }

    init(saturating value: CGFloat) {
        self.init(saturating: Double(value))
    }
}

extension Int16 {
    init(saturating value: Double) {
        self = value >= 0x1p15 ? .max : value <= -0x1p15 ? .min : value.isNaN ? 0 : Int16(value)
    }

    init(saturating value: Float) {
        self.init(saturating: Double(value))
    }

    init(saturating value: CGFloat) {
        self.init(saturating: Double(value))
    }
}

extension Int8 {
    init(saturating value: Double) {
        self = value >= 0x1p7 ? .max : value <= -0x1p7 ? .min : value.isNaN ? 0 : Int8(value)
    }

    init(saturating value: Float) {
        self.init(saturating: Double(value))
    }

    init(saturating value: CGFloat) {
        self.init(saturating: Double(value))
    }
}

extension UInt {
    init(saturating value: Double) {
        self = value >= 0x1p64 ? .max : value <= 0.0 ? .min : value.isNaN ? 0 : UInt(value)
    }

    init(saturating value: Float) {
        self.init(saturating: Double(value))
    }

    init(saturating value: CGFloat) {
        self.init(saturating: Double(value))
    }
}

extension UInt64 {
    init(saturating value: Double) {
        self = value >= 0x1p64 ? .max : value <= 0.0 ? .min : value.isNaN ? 0 : UInt64(value)
    }

    init(saturating value: Float) {
        self.init(saturating: Double(value))
    }

    init(saturating value: CGFloat) {
        self.init(saturating: Double(value))
    }
}

extension UInt32 {
    init(saturating value: Double) {
        self = value >= 0x1p32 ? .max : value <= 0.0 ? .min : value.isNaN ? 0 : UInt32(value)
    }

    init(saturating value: Float) {
        self.init(saturating: Double(value))
    }

    init(saturating value: CGFloat) {
        self.init(saturating: Double(value))
    }
}

extension UInt16 {
    init(saturating value: Double) {
        self = value >= 0x1p16 ? .max : value <= 0.0 ? .min : value.isNaN ? 0 : UInt16(value)
    }

    init(saturating value: Float) {
        self.init(saturating: Double(value))
    }

    init(saturating value: CGFloat) {
        self.init(saturating: Double(value))
    }
}

extension UInt8 {
    init(saturating value: Double) {
        self = value >= 0x1p8 ? .max : value <= 0.0 ? .min : value.isNaN ? 0 : UInt8(value)
    }

    init(saturating value: Float) {
        self.init(saturating: Double(value))
    }

    init(saturating value: CGFloat) {
        self.init(saturating: Double(value))
    }
}
