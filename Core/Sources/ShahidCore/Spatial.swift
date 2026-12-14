import Foundation

/// Small matrix helpers for the virtual rooms. Column major, right handed, camera looks along -z.
public struct Matrix4: Sendable, Equatable {
    public var c0, c1, c2, c3: SIMD4<Float>

    public init(_ c0: SIMD4<Float>, _ c1: SIMD4<Float>, _ c2: SIMD4<Float>, _ c3: SIMD4<Float>) {
        self.c0 = c0
        self.c1 = c1
        self.c2 = c2
        self.c3 = c3
    }

    public static let identity = Matrix4([1, 0, 0, 0], [0, 1, 0, 0], [0, 0, 1, 0], [0, 0, 0, 1])

    public static func * (m: Matrix4, v: SIMD4<Float>) -> SIMD4<Float> {
        m.c0 * v.x + m.c1 * v.y + m.c2 * v.z + m.c3 * v.w
    }

    public static func * (a: Matrix4, b: Matrix4) -> Matrix4 {
        Matrix4(a * b.c0, a * b.c1, a * b.c2, a * b.c3)
    }

    /// Depth 0...1 as Metal expects.
    public static func perspective(tanHalfFovY: Float, aspect: Float, near: Float, far: Float) -> Matrix4 {
        let y = 1 / tanHalfFovY
        let z = far / (near - far)
        return Matrix4([y / aspect, 0, 0, 0], [0, y, 0, 0], [0, 0, z, -1], [0, 0, z * near, 0])
    }

    public static func translation(_ t: SIMD3<Float>) -> Matrix4 {
        Matrix4([1, 0, 0, 0], [0, 1, 0, 0], [0, 0, 1, 0], [t.x, t.y, t.z, 1])
    }
}

/// Where the viewer looks. Yaw turns left (positive), pitch looks up (positive).
public struct ViewAngles: Sendable, Equatable {
    public var yaw: Float
    public var pitch: Float

    public init(yaw: Float = 0, pitch: Float = 0) {
        self.yaw = yaw
        self.pitch = pitch
    }

    /// Camera axes in world space: right, up, back.
    public var basis: (SIMD3<Float>, SIMD3<Float>, SIMD3<Float>) {
        let cy = cosf(yaw), sy = sinf(yaw), cp = cosf(pitch), sp = sinf(pitch)
        let right = SIMD3<Float>(cy, 0, -sy)
        let back = SIMD3<Float>(sy * cp, -sp, cy * cp)
        let up = SIMD3<Float>(sy * sp, cp, cy * sp)
        return (right, up, back)
    }

    /// World to camera.
    public func viewMatrix(eye: SIMD3<Float>) -> Matrix4 {
        let (r, u, b) = basis
        let rotation = Matrix4([r.x, u.x, b.x, 0], [r.y, u.y, b.y, 0], [r.z, u.z, b.z, 0], [0, 0, 0, 1])
        return rotation * Matrix4.translation(-eye)
    }
}

/// How the viewer sits in the virtual room. Distances are metres.
public struct RoomSetup: Codable, Sendable, Equatable {
    public var width: Float = 8
    public var distance: Float = 7
    /// 0 flat, 1 wraps around the viewer.
    public var curvature: Float = 0.3
    public var height: Float = 0
    public var showSeats = true
    public var reflection: Float = 0.35

    public init(width: Float = 8, distance: Float = 7, curvature: Float = 0.3, height: Float = 0,
                showSeats: Bool = true, reflection: Float = 0.35) {
        self.width = width
        self.distance = distance
        self.curvature = curvature
        self.height = height
        self.showSeats = showSeats
        self.reflection = reflection
    }
}

public enum RoomMesh {
    /// Eye height in the room.
    public static let eye = SIMD3<Float>(0, 1.2, 0)

    /// Point of the screen at u across (0 left) and v down (0 top).
    public static func screenPoint(u: Float, v: Float, setup: RoomSetup, aspect: Float) -> SIMD3<Float> {
        let width = setup.width
        let height = width / max(aspect, 0.1)
        let centreY = eye.y + max(height / 2 - 1.1, 0) + setup.height
        let y = centreY + (0.5 - v) * height
        let across = (u - 0.5) * width
        // Curvature 1 centres the arc on the viewer; 0 is flat.
        if setup.curvature < 0.01 { return SIMD3(across, y, -setup.distance) }
        let radius = setup.distance / setup.curvature
        let angle = across / radius
        return SIMD3(radius * sinf(angle), y, -setup.distance + radius * (1 - cosf(angle)))
    }

    /// Triangles for the screen, its reflection on the floor, seats and aisle lamps.
    public static func build(setup: RoomSetup, aspect: Float) -> [MeshVertex] {
        var vertices: [MeshVertex] = []
        let columns = 48
        func quad(_ a: MeshVertex, _ b: MeshVertex, _ c: MeshVertex, _ d: MeshVertex) {
            vertices.append(contentsOf: [a, b, c, c, b, d])
        }
        for i in 0..<columns {
            let u0 = Float(i) / Float(columns), u1 = Float(i + 1) / Float(columns)
            let t0 = screenPoint(u: u0, v: 0, setup: setup, aspect: aspect)
            let t1 = screenPoint(u: u1, v: 0, setup: setup, aspect: aspect)
            let b0 = screenPoint(u: u0, v: 1, setup: setup, aspect: aspect)
            let b1 = screenPoint(u: u1, v: 1, setup: setup, aspect: aspect)
            quad(MeshVertex(t0, u: u0, v: 0, kind: 0), MeshVertex(b0, u: u0, v: 1, kind: 0),
                 MeshVertex(t1, u: u1, v: 0, kind: 0), MeshVertex(b1, u: u1, v: 1, kind: 0))
            if setup.reflection > 0 {
                // A strip on the floor from below the screen towards the viewer.
                let near0 = SIMD3(b0.x * 0.55, 0.001, b0.z * 0.45)
                let near1 = SIMD3(b1.x * 0.55, 0.001, b1.z * 0.45)
                let far0 = SIMD3(b0.x, 0.001, b0.z), far1 = SIMD3(b1.x, 0.001, b1.z)
                quad(MeshVertex(far0, u: u0, v: 1, kind: 1, shade: setup.reflection),
                     MeshVertex(near0, u: u0, v: 0.3, kind: 1, shade: 0),
                     MeshVertex(far1, u: u1, v: 1, kind: 1, shade: setup.reflection),
                     MeshVertex(near1, u: u1, v: 0.3, kind: 1, shade: 0))
            }
        }
        guard setup.showSeats else { return vertices }
        func box(_ low: SIMD3<Float>, _ high: SIMD3<Float>, kind: Float, shade: Float) {
            func p(_ x: Bool, _ y: Bool, _ z: Bool) -> SIMD3<Float> {
                SIMD3(x ? high.x : low.x, y ? high.y : low.y, z ? high.z : low.z)
            }
            func face(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>, _ d: SIMD3<Float>, _ s: Float) {
                quad(MeshVertex(a, kind: kind, shade: s), MeshVertex(b, kind: kind, shade: s),
                     MeshVertex(c, kind: kind, shade: s), MeshVertex(d, kind: kind, shade: s))
            }
            face(p(false, true, false), p(false, false, false), p(true, true, false), p(true, false, false), shade * 0.6)
            face(p(false, true, true), p(false, false, true), p(true, true, true), p(true, false, true), shade * 0.8)
            face(p(false, true, false), p(false, true, true), p(true, true, false), p(true, true, true), shade * 1.4)
            face(p(false, true, true), p(false, false, true), p(false, true, false), p(false, false, false), shade)
            face(p(true, true, true), p(true, false, true), p(true, true, false), p(true, false, false), shade)
        }
        // Rows of seat backs in front of the viewer, lower than the eye.
        let rows = max(Int(setup.distance * 0.45), 1)
        for row in 1...rows {
            let z = -Float(row) * 1.1 - 0.3
            let top = 0.55 - Float(row) * 0.05
            for seat in -6...6 {
                let x = Float(seat) * 0.7
                box(SIMD3(x - 0.28, -0.4, z - 0.08), SIMD3(x + 0.28, top, z + 0.08), kind: 2, shade: 1)
            }
        }
        for row in 0...Int(setup.distance) {
            let z = -Float(row)
            box(SIMD3(-5.02, 0.02, z - 0.03), SIMD3(-4.98, 0.05, z + 0.03), kind: 3, shade: 0.6)
            box(SIMD3(4.98, 0.02, z - 0.03), SIMD3(5.02, 0.05, z + 0.03), kind: 3, shade: 0.6)
        }
        return vertices
    }
}
