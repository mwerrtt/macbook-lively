// Developer tool that renders the built-in wallpapers.
// Usage: LoopRenderer <output folder> [--stills] [--size 3840x2160] [--seconds 12]
import AVFoundation
import CoreImage
import Metal

struct Uniforms { var size: SIMD2<Float>; var phase: Float; var scene: UInt32 }
let scenes = ["aurora", "dunes", "deep"]

var arguments = Array(CommandLine.arguments.dropFirst())
func option(_ name: String) -> String? {
    guard let i = arguments.firstIndex(of: name), i + 1 < arguments.count else { return nil }
    let value = arguments[i + 1]
    arguments.removeSubrange(i...i + 1)
    return value
}
let size = (option("--size") ?? "3840x2160").split(separator: "x").compactMap { Int($0) }
let seconds = Int(option("--seconds") ?? "12") ?? 12
let stills = arguments.contains("--stills")
guard let folder = arguments.first(where: { !$0.hasPrefix("--") }), size.count == 2 else {
    fatalError("Usage: LoopRenderer <output folder> [--stills] [--size WxH] [--seconds N]")
}
let (width, height) = (size[0], size[1])
let output = URL(fileURLWithPath: folder, isDirectory: true)
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

let device = MTLCreateSystemDefaultDevice()!
let queue = device.makeCommandQueue()!
let pipeline = try device.makeComputePipelineState(function: device.makeLibrary(source: shaderSource, options: nil).makeFunction(name: "render")!)
var textureCache: CVMetalTextureCache!
CVMetalTextureCacheCreate(nil, nil, device, nil, &textureCache)

func draw(scene: Int, phase: Float, into buffer: CVPixelBuffer) {
    var wrapped: CVMetalTexture?
    CVMetalTextureCacheCreateTextureFromImage(nil, textureCache, buffer, nil, .rgba16Float, width, height, 0, &wrapped)
    let commands = queue.makeCommandBuffer()!, encoder = commands.makeComputeCommandEncoder()!
    var uniforms = Uniforms(size: [Float(width), Float(height)], phase: phase, scene: UInt32(scene))
    encoder.setComputePipelineState(pipeline)
    encoder.setTexture(CVMetalTextureGetTexture(wrapped!), index: 0)
    encoder.setBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
    encoder.dispatchThreads(MTLSize(width: width, height: height, depth: 1), threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1))
    encoder.endEncoding()
    commands.commit()
    commands.waitUntilCompleted()
    if let error = commands.error { fatalError("\(error)") }
}

let bufferAttributes: [String: Any] = [
    kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_64RGBAHalf,
    kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height,
    kCVPixelBufferMetalCompatibilityKey as String: true, kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
]

for (index, name) in scenes.enumerated() {
    if stills {
        var buffer: CVPixelBuffer!
        CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_64RGBAHalf, bufferAttributes as CFDictionary, &buffer)
        draw(scene: index, phase: 0.2, into: buffer)
        CVBufferSetAttachment(buffer, kCVImageBufferCGColorSpaceKey, CGColorSpace(name: CGColorSpace.sRGB)!, .shouldPropagate)
        try CIContext().writePNGRepresentation(of: CIImage(cvPixelBuffer: buffer), to: output.appendingPathComponent("\(name).png"), format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
        print(name)
        continue
    }
    let url = output.appendingPathComponent("\(name).mov")
    try? FileManager.default.removeItem(at: url)
    let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
    let bt709: [String: Any] = [
        AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
        AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
        AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
    ]
    let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
        AVVideoCodecKey: AVVideoCodecType.hevc, AVVideoWidthKey: width, AVVideoHeightKey: height,
        AVVideoColorPropertiesKey: bt709,
        AVVideoCompressionPropertiesKey: [
            AVVideoAverageBitRateKey: 11_000_000, AVVideoMaxKeyFrameIntervalKey: 60, AVVideoExpectedSourceFrameRateKey: 30,
            AVVideoProfileLevelKey: "HEVC_Main10_AutoLevel",
        ],
    ])
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: bufferAttributes)
    writer.add(input)
    writer.startWriting()
    writer.startSession(atSourceTime: .zero)
    let frames = seconds * 30
    for frame in 0..<frames {
        while !input.isReadyForMoreMediaData { usleep(2000) }
        var buffer: CVPixelBuffer!
        CVPixelBufferPoolCreatePixelBuffer(nil, adaptor.pixelBufferPool!, &buffer)
        for (key, value) in [(kCVImageBufferColorPrimariesKey, kCVImageBufferColorPrimaries_ITU_R_709_2), (kCVImageBufferTransferFunctionKey, kCVImageBufferTransferFunction_ITU_R_709_2)] {
            CVBufferSetAttachment(buffer, key, value, .shouldPropagate)
        }
        draw(scene: index, phase: Float(frame) / Float(frames), into: buffer)
        guard adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: 30)) else { fatalError("\(writer.error!)") }
    }
    input.markAsFinished()
    let done = DispatchSemaphore(value: 0)
    writer.finishWriting { done.signal() }
    done.wait()
    guard writer.status == .completed else { fatalError("\(writer.error!)") }
    print(name, "done")
}
