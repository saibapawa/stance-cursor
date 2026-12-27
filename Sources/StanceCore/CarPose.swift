import CoreGraphics
import Foundation

/// Where the car is and how it is moving in one frame.
public struct CarPose: Equatable, Sendable {
    /// The car's center, in screen points.
    public var position: CGPoint
    /// Radians, 0 = +x, counter-clockwise positive.
    public var heading: Double
    /// Points per second.
    public var speed: Double
    /// Points per second squared, along the heading.
    public var accel: Double
    /// Radians per second.
    public var turnRate: Double
    public var scale: Double
    public var opacity: Double

    public init(
        position: CGPoint, heading: Double, speed: Double = 0, accel: Double = 0,
        turnRate: Double = 0, scale: Double = 1, opacity: Double = 1
    ) {
        self.position = position
        self.heading = heading
        self.speed = speed
        self.accel = accel
        self.turnRate = turnRate
        self.scale = scale
        self.opacity = opacity
    }
}
