import CoreGraphics
import simd

/// One puff of smoke, in screen points.
struct Particle {
    var position: SIMD2<Double>
    var velocity: SIMD2<Double>
    var age = 0.0
    var life: Double
    /// Its radius when new and when gone.
    var radius: (start: Double, end: Double)
    /// 0 = black, 1 = white.
    var shade: Float
    var alpha: Float

    /// 0 when new, 1 when gone.
    var spent: Double { age / life }
}

/// Tire smoke and exhaust puffs. It never holds more than `capacity` particles, and never
/// allocates after it is made.
struct ParticlePool {
    static let capacity = 64

    private(set) var live: [Particle] = []
    private var seed: UInt64 = 0x2545_F491_4F6C_DD1D

    init() {
        live.reserveCapacity(Self.capacity)
    }

    /// A repeatable random number from -1 to 1.
    mutating func jitter() -> Double {
        seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return Double(seed >> 40) / Double(1 << 23) - 1
    }

    /// When the pool is full, the new particle replaces the one nearest its end.
    mutating func emit(_ particle: Particle) {
        if live.count < Self.capacity {
            live.append(particle)
        } else if let oldest = live.indices.max(by: { live[$0].spent < live[$1].spent }) {
            live[oldest] = particle
        }
    }

    mutating func step(dt: Double) {
        guard dt > 0 else { return }
        // Smoke slows as it spreads.
        let drag = exp(-2.5 * dt)
        var index = 0
        while index < live.count {
            live[index].age += dt
            if live[index].age >= live[index].life {
                live.swapAt(index, live.count - 1)
                live.removeLast()
            } else {
                live[index].position += live[index].velocity * dt
                live[index].velocity *= drag
                index += 1
            }
        }
    }

    mutating func removeAll() {
        live.removeAll(keepingCapacity: true)
    }
}
