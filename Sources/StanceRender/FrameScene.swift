import CoreGraphics
import Foundation
import StanceCore

/// Everything the renderer needs to draw one frame of one car.
public struct FrameScene: Sendable {
    public var car: Car
    public var paint: CarSpec.Paint
    /// `position` is half a car length behind the foot of the car's nose, along `heading`, on the
    /// screen. The nose stays there at every heading, though the car looks shorter driving up or
    /// down the screen than across it.
    public var pose: CarPose
    public var motion: BodyMotion
    public var reaction: ReactionState
    /// Screen points per meter of car, before `pose.scale`.
    public var pointsPerMeter: Double

    public init(
        car: Car, paint: CarSpec.Paint, pose: CarPose, motion: BodyMotion, reaction: ReactionState,
        pointsPerMeter: Double
    ) {
        self.car = car
        self.paint = paint
        self.pose = pose
        self.motion = motion
        self.reaction = reaction
        self.pointsPerMeter = pointsPerMeter
    }
}

/// The parts of a frame that can be drawn apart, so the light on the ground can sit under the car
/// in a view of its own.
public struct SceneLayers: OptionSet, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }

    /// The car with its lamp glows and smoke.
    public static let car = SceneLayers(rawValue: 1)
    /// The light thrown onto the clicked spot.
    public static let beam = SceneLayers(rawValue: 2)
    public static let all: SceneLayers = [.car, .beam]
}

/// The color of the line around the car: dark over light surroundings, light over dark ones.
public enum OutlineTone: Sendable {
    case dark, light
}

extension CarPose {
    /// The pose of a car standing with the middle of its footprint on the screen point `middle`,
    /// turned `angle` radians on the ground from nose-to-the-right. `length` is the car's length
    /// on screen, in points.
    public static func turntable(middle: CGPoint, angle: Double, length: Double) -> CarPose {
        let squash = Double(sin(cameraTilt))
        // The pose's heading is the one seen on screen, and its position is half a length behind
        // the nose along that heading.
        let heading = atan2(squash * sin(angle), cos(angle))
        let half = length / 2
        return CarPose(
            position: CGPoint(
                x: middle.x + half * (cos(angle) - cos(heading)),
                y: middle.y + half * (squash * sin(angle) - sin(heading))),
            heading: heading)
    }
}
