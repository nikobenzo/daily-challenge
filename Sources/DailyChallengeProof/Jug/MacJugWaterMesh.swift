import AppKit
import RealityKit
import simd

// The Mac's port of iOS/DailyChallenge/Jug/JugWaterMesh.swift: the same code with AppKit's colours.
// `LowLevelMesh` needs macOS 15; on macOS 14 the still picture stands in for the jug (`MacJugView`).

/// Draws the jug's water: the part of the glass's inside that lies under the water's surface, closed
/// by the surface itself. The body is the vessel's own grid (`JugVessel`), each column cut
/// where it crosses the surface, so the water fills the glass's real shape, neck and lip included,
/// and stays level however the glass turns. The vertices are rewritten in place when the surface
/// moves: nothing is made while the jug runs, and no custom shader is involved.
@available(macOS 15, *)
@MainActor
final class MacJugWaterMesh {
    /// Put this under the model, in the skeleton's space, and give it `JugDirector.Frame.vessel`.
    let entity = Entity()
    /// Triangles drawn, for the record: the wall's two per grid cell and the surface's fan.
    let triangles: Int

    /// How often the vertices were written: what "the water is not redrawn for nothing" is counted by.
    private(set) var writes = 0

    private let vessel: JugVessel
    private let mesh: LowLevelMesh
    /// The mesh itself, inside `entity`, where it can be turned about the vessel's middle.
    private let body = Entity()
    /// What was asked for last, the surface the vertices were last written for, and the way that
    /// surface faces as it is shown now (the same, unless the body has been turned since).
    private var shown: JugWaterSurface?
    private var written: JugWaterSurface?
    private var facing = SIMD3<Float>(0, 1, 0)
    /// The farthest the glass's inside reaches sideways from the vessel's own axis: how far a turn
    /// of the surface moves its edge.
    private let reach: Float
    /// The belly is a ball around the vessel's middle. These are the height and the sideways reach
    /// of the highest ring of the grid that still lies on it; nil for a vessel with no such belly.
    private let ballTop: (height: Float, reach: Float)?
    /// How far the surface may stand from the one last written before the vertices are written again,
    /// in metres: a tenth of a millimetre of the model, about a tenth of a point at the popup's size.
    /// Writing the vertices is what makes the renderer send the mesh to the graphics chip again, and
    /// a jug that only breathes and sways should not pay for that at every frame. Each comparison
    /// is against what was last written, so the error never adds up.
    static let unseen: Float = 0.0001
    /// How near the ball a ring of the grid has to lie to count as part of it, in metres.
    private static let onTheBall: Float = 0.00002
    /// Floats per vertex: a position and a direction.
    private nonisolated static let stride = 6

    static let body = NSColor(srgbRed: 0.07, green: 0.24, blue: 0.94, alpha: 1)
    /// The surface is a little lighter than the body, so the level reads as a line also where the
    /// surface is seen almost edge-on.
    static let surface = NSColor(srgbRed: 0.16, green: 0.36, blue: 0.98, alpha: 1)
    static let glow: Float = 0.3

    init(vessel: JugVessel) throws {
        self.vessel = vessel
        reach = vessel.points.reduce(0) { max($0, simd_length(SIMD2($1.x, $1.z))) }
        // Rings of the grid, from the floor up, for as long as every point is as far from the middle
        // as the first ring is.
        let radius = simd_length(vessel.point(row: 1, column: 0))
        var top: (height: Float, reach: Float)?
        for row in 1..<vessel.rows {
            let ring = (0..<vessel.columns).map { vessel.point(row: row, column: $0) }
            guard ring.allSatisfy({ abs(simd_length($0) - radius) <= Self.onTheBall }) else { break }
            top = (ring.map(\.y).min() ?? 0, ring.map { simd_length(SIMD2($0.x, $0.z)) }.max() ?? 0)
        }
        ballTop = top
        let rows = vessel.rows, columns = vessel.columns
        let wall = rows * columns
        let wallIndices = (rows - 1) * columns * 6, capIndices = columns * 3
        triangles = (wallIndices + capIndices) / 3

        var descriptor = LowLevelMesh.Descriptor()
        descriptor.vertexCapacity = wall + columns + 1
        descriptor.vertexAttributes = [
            .init(semantic: .position, format: .float3, offset: 0),
            .init(semantic: .normal, format: .float3, offset: 3 * MemoryLayout<Float>.stride)
        ]
        descriptor.vertexLayouts = [.init(bufferIndex: 0, bufferStride: Self.stride * MemoryLayout<Float>.stride)]
        descriptor.indexCapacity = wallIndices + capIndices
        descriptor.indexType = .uint16
        mesh = try LowLevelMesh(descriptor: descriptor)

        // Which way round the grid runs decides which side of a triangle faces out.
        let row = rows / 2
        let along = vessel.point(row: row, column: 1) - vessel.point(row: row, column: 0)
        let upward = vessel.point(row: row + 1, column: 0) - vessel.point(row: row, column: 0)
        let outward = simd_dot(simd_cross(along, upward), vessel.normals[row * columns]) > 0
        mesh.withUnsafeMutableIndices { raw in
            let indices = raw.bindMemory(to: UInt16.self)
            var at = 0
            func triangle(_ a: Int, _ b: Int, _ c: Int, flipped: Bool) {
                indices[at] = UInt16(a)
                indices[at + 1] = UInt16(flipped ? c : b)
                indices[at + 2] = UInt16(flipped ? b : c)
                at += 3
            }
            for row in 0..<(rows - 1) {
                for column in 0..<columns {
                    let next = (column + 1) % columns
                    let a = row * columns + column, b = row * columns + next
                    let c = (row + 1) * columns + column, d = (row + 1) * columns + next
                    triangle(a, b, c, flipped: !outward)
                    triangle(b, d, c, flipped: !outward)
                }
            }
            // The surface: a fan from its middle, facing up.
            for column in 0..<columns {
                triangle(wall + columns, wall + column, wall + (column + 1) % columns, flipped: !outward)
            }
        }
        var low = SIMD3<Float>(repeating: .infinity), high = SIMD3<Float>(repeating: -.infinity)
        for point in vessel.points {
            low = simd_min(low, point)
            high = simd_max(high, point)
        }
        let bounds = BoundingBox(min: low, max: high)
        mesh.parts.replaceAll([
            LowLevelMesh.Part(indexOffset: 0, indexCount: wallIndices, topology: .triangle, materialIndex: 0,
                              bounds: bounds),
            LowLevelMesh.Part(indexOffset: wallIndices * MemoryLayout<UInt16>.stride, indexCount: capIndices,
                              topology: .triangle, materialIndex: 1, bounds: bounds)
        ])
        entity.name = "JugWater"
        body.name = "JugWaterBody"
        body.components.set(ModelComponent(mesh: try MeshResource(from: mesh),
                                           materials: [Self.material(Self.body), Self.material(Self.surface)]))
        entity.addChild(body)
        entity.isEnabled = false
    }

    static func material(_ colour: NSColor) -> PhysicallyBasedMaterial {
        var water = PhysicallyBasedMaterial()
        water.baseColor = .init(tint: colour)
        water.emissiveColor = .init(color: colour)
        water.emissiveIntensity = glow
        water.roughness = 0.5
        water.specular = 0.5
        return water
    }

    /// Whether all the water under `surface` lies in the belly's ball: the surface passes below
    /// every point of the ball's highest ring, however it leans.
    private func liesInTheBall(_ surface: JugWaterSurface) -> Bool {
        guard let ballTop else { return false }
        let level = surface.normal.y, lean = max(0, 1 - level * level).squareRoot()
        return level * ballTop.height - lean * ballTop.reach > surface.height
    }

    /// Puts the water under `surface`. Returns whether what is drawn changed. The vertices are
    /// written again only when they have to be:
    /// - While the water lies in the belly's ball and its level holds, the body is turned about the
    ///   ball's middle instead. A ball looks the same however it is turned, so this is the same
    ///   water, exactly, and costs one transform. A jug that only breathes and sways, up to about
    ///   seven eighths full, writes nothing.
    /// - Water that reaches the neck is written again once its surface has moved `unseen`.
    /// - A surface wanted `exactly` is always written (the stills).
    @discardableResult func show(_ surface: JugWaterSurface, exactly: Bool = false) -> Bool {
        guard surface != shown else { return false }
        shown = surface
        guard !surface.isEmpty else {
            written = nil
            if entity.isEnabled { entity.isEnabled = false }
            return true
        }
        if !exactly, let written, abs(surface.height - written.height) <= Self.unseen {
            if liesInTheBall(surface), liesInTheBall(written) {
                facing = surface.normal
                body.orientation = simd_quatf(from: written.normal, to: surface.normal)
                return true
            }
            if simd_length(surface.normal - facing) * reach <= Self.unseen { return false }
        }
        written = surface
        facing = surface.normal
        body.orientation = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
        writes += 1
        let rows = vessel.rows, columns = vessel.columns
        let normal = surface.normal, height = surface.height
        vessel.points.withUnsafeBufferPointer { points in
            vessel.normals.withUnsafeBufferPointer { normals in
                mesh.replaceUnsafeMutableBytes(bufferIndex: 0) { raw in
                    let out = raw.bindMemory(to: Float.self)
                    func write(_ index: Int, _ position: SIMD3<Float>, _ direction: SIMD3<Float>) {
                        let at = index * Self.stride
                        out[at] = position.x
                        out[at + 1] = position.y
                        out[at + 2] = position.z
                        out[at + 3] = direction.x
                        out[at + 4] = direction.y
                        out[at + 5] = direction.z
                    }
                    var middle = SIMD3<Float>.zero
                    for column in 0..<columns {
                        // Up the column until it comes through the surface; from there on every point
                        // of it stays at the crossing, which closes the wall along the water's edge.
                        var edge = points[column], facing = normals[column]
                        var under = true
                        var below = simd_dot(normal, edge) - height
                        write(column, edge, facing)
                        for row in 1..<rows {
                            let index = row * columns + column
                            if under {
                                let point = points[index]
                                let above = simd_dot(normal, point) - height
                                if above < 0 {
                                    edge = point
                                    facing = normals[index]
                                    below = above
                                } else {
                                    let part = above > below ? min(max(-below / (above - below), 0), 1) : 0
                                    edge += (point - edge) * part
                                    facing = simd_normalize(facing + (normals[index] - facing) * part)
                                    under = false
                                }
                            }
                            write(index, edge, facing)
                        }
                        write(rows * columns + column, edge, normal)
                        middle += edge
                    }
                    write(rows * columns + columns, middle / Float(columns), normal)
                }
            }
        }
        if !entity.isEnabled { entity.isEnabled = true }
        return true
    }
}

/// The pieces of water that run over the lip: `JugSpill.pieces` small bodies made when the model
/// loads and used again for every overflow.
@available(macOS 15, *)
@MainActor
final class MacJugSpillPieces {
    /// Put this under the model, in the skeleton's space.
    let entity = Entity()
    /// Triangles drawn while every piece is in the air.
    let triangles: Int
    private var pieces: [Entity] = []
    private var shown = [JugSpillPiece](repeating: JugSpillPiece(), count: JugSpill.pieces)
    /// What stays on the floor beside a jug that has run over.
    private let puddle = Entity()
    private var puddleShown: (place: SIMD3<Float>, size: Float) = (.zero, 0)
    private let up: SIMD3<Float>
    /// The puddle: how far it reaches at its fullest and how high it stands (metres), and how much
    /// of the floor shows through it.
    private static let puddleReach: Float = 0.0135, puddleDepth: Float = 0.0007, puddleOpacity: Float = 0.82
    /// How much of its height a piece keeps once it lies flat on the floor.
    private static let flattened: Float = 0.22
    /// A falling piece is drawn out along its way: by this much for every metre a second, and no
    /// more than `longest` times its width.
    private static let drawnOut: Float = 0.9, longest: Float = 1.7
    /// The ball a piece is made of: bands from pole to pole, and points round each.
    private static let bands = 8, round = 16

    init(up: SIMD3<Float>) throws {
        self.up = up
        entity.name = "JugSpill"
        var points: [SIMD3<Float>] = []
        for band in 0...Self.bands {
            let latitude = Float.pi * (Float(band) / Float(Self.bands) - 0.5)
            for step in 0..<Self.round {
                let longitude = 2 * Float.pi * Float(step) / Float(Self.round)
                points.append(SIMD3(cos(latitude) * cos(longitude), sin(latitude), cos(latitude) * sin(longitude)))
            }
        }
        var indices: [UInt32] = []
        for band in 0..<Self.bands {
            for step in 0..<Self.round {
                let next = (step + 1) % Self.round
                let a = UInt32(band * Self.round + step), b = UInt32(band * Self.round + next)
                let c = UInt32((band + 1) * Self.round + step), d = UInt32((band + 1) * Self.round + next)
                // At a pole one of a cell's two triangles has no area.
                if band > 0 { indices += [a, c, b] }
                if band < Self.bands - 1 { indices += [b, c, d] }
            }
        }
        var ball = MeshDescriptor(name: "JugSpillPiece")
        ball.positions = MeshBuffers.Positions(points)
        ball.normals = MeshBuffers.Normals(points)
        ball.primitives = .triangles(indices)
        let mesh = try MeshResource.generate(from: [ball])
        triangles = indices.count / 3 * (JugSpill.pieces + 1)
        let material = MacJugWaterMesh.material(MacJugWaterMesh.surface)
        puddle.name = "JugPuddle"
        puddle.components.set(ModelComponent(mesh: mesh, materials: [material]))
        puddle.components.set(OpacityComponent(opacity: 0))
        puddle.isEnabled = false
        entity.addChild(puddle)
        for _ in 0..<JugSpill.pieces {
            let piece = Entity()
            piece.components.set(ModelComponent(mesh: mesh, materials: [material]))
            piece.components.set(OpacityComponent(opacity: 1))
            piece.isEnabled = false
            entity.addChild(piece)
            pieces.append(piece)
        }
    }

    /// Returns whether anything changed.
    @discardableResult func show(_ spill: [JugSpillPiece], puddle place: SIMD3<Float>, size: Float) -> Bool {
        var changed = false
        if place != puddleShown.place || size != puddleShown.size {
            puddleShown = (place, size)
            changed = true
            if size <= 0 {
                if puddle.isEnabled { puddle.isEnabled = false }
            } else {
                // It spreads as it comes and lies flat: the ball's own axis is up.
                let reach = Self.puddleReach * (0.45 + 0.55 * size)
                puddle.transform = Transform(scale: SIMD3(reach, Self.puddleDepth, reach * 0.8),
                                             rotation: simd_quatf(from: SIMD3(0, 1, 0), to: up),
                                             translation: place + up * Self.puddleDepth * 0.5)
                puddle.components.set(OpacityComponent(opacity: Self.puddleOpacity * min(1, size * 1.5)))
                if !puddle.isEnabled { puddle.isEnabled = true }
            }
        }
        for index in pieces.indices where index < spill.count && spill[index] != shown[index] {
            let drop = spill[index]
            shown[index] = drop
            changed = true
            let piece = pieces[index]
            guard drop.radius > 0, drop.opacity > 0 else {
                if piece.isEnabled { piece.isEnabled = false }
                continue
            }
            // The ball's own axis (its y) points along the piece's way while it falls, and up once it
            // lies on the floor, where it spreads out and keeps little of its height.
            let speed = simd_length(drop.velocity)
            let falling = speed > 0.02
            let along = falling ? drop.velocity / speed : up
            let tall = falling ? min(Self.longest, 1 + Self.drawnOut * speed) : 1 - (1 - Self.flattened) * drop.flat
            piece.transform = Transform(scale: SIMD3(drop.radius, drop.radius * tall, drop.radius),
                                        rotation: simd_quatf(from: SIMD3(0, 1, 0), to: along),
                                        translation: drop.position)
            piece.components.set(OpacityComponent(opacity: drop.opacity))
            if !piece.isEnabled { piece.isEnabled = true }
        }
        return changed
    }
}
