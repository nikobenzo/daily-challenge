// Lifts the subjects out of a picture with Vision (on this Mac, nothing is sent anywhere) and writes
// their soft mask as a greyscale PNG of the picture's own size: white is subject, black is ground.
//
//   swiftc -O design/brand-art/tools/subject-mask.swift -o /tmp/subject-mask
//   /tmp/subject-mask <picture> <mask.png>
//
// It is the starting point of the badge cut-outs only (see cut_badges.py): Vision finds what is a
// badge and what is ground or floor shadow, but its edge is too coarse to ship.

import CoreImage
import Foundation
import ImageIO
import UniformTypeIdentifiers
import Vision

let arguments = CommandLine.arguments
guard arguments.count == 3 else {
    FileHandle.standardError.write(Data("usage: subject-mask <picture> <mask.png>\n".utf8))
    exit(2)
}
let source = URL(fileURLWithPath: arguments[1]), target = URL(fileURLWithPath: arguments[2])
guard let image = CIImage(contentsOf: source) else {
    FileHandle.standardError.write(Data("cannot read \(source.path)\n".utf8))
    exit(1)
}

let request = VNGenerateForegroundInstanceMaskRequest()
let handler = VNImageRequestHandler(ciImage: image)
do {
    try handler.perform([request])
    guard let found = request.results?.first else {
        FileHandle.standardError.write(Data("Vision found no subject\n".utf8))
        exit(1)
    }
    let buffer = try found.generateScaledMaskForImage(forInstances: found.allInstances, from: handler)
    let mask = CIImage(cvPixelBuffer: buffer)
    let context = CIContext(options: [.workingColorSpace: NSNull(), .outputColorSpace: NSNull()])
    guard let grey = CGColorSpace(name: CGColorSpace.linearGray) else { exit(1) }
    try context.writePNGRepresentation(of: mask, to: target, format: .L8, colorSpace: grey)
    print("subjects: \(found.allInstances.count), mask \(Int(mask.extent.width)) x \(Int(mask.extent.height)) -> \(target.path)")
} catch {
    FileHandle.standardError.write(Data("Vision failed: \(error)\n".utf8))
    exit(1)
}
