import Foundation
import CoreImage
import Metal
import CoreGraphics
setbuf(stdout, nil)
let url = URL(fileURLWithPath: "/tmp/yuze_brand_samples/Fuji/DSCF0119.RAF")
guard let filter = CIRAWFilter(imageURL: url), let out = filter.outputImage else { print("no filter"); exit(1) }
let scale: CGFloat = 512 / max(out.extent.width, out.extent.height)
let img = out.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
let w = Int(img.extent.width.rounded(.down)), h = Int(img.extent.height.rounded(.down))
guard let dev = MTLCreateSystemDefaultDevice(), let q = dev.makeCommandQueue() else { exit(2) }
let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!
let contexts: [(String, CIContext)] = [
  ("mtlDevice", CIContext(mtlDevice: dev, options: [.cacheIntermediates: false])),
  ("mtlQueue+sRGB", CIContext(mtlCommandQueue: q, options: [.cacheIntermediates: false, .workingColorSpace: sRGB, .outputColorSpace: sRGB]))
]
let formats: [(String, MTLPixelFormat, Int)] = [("rgba8", .rgba8Unorm, 4), ("bgra8", .bgra8Unorm, 4), ("rgba16Float", .rgba16Float, 8)]
for (cname, ctx) in contexts {
  for (fname, fmt, bpp) in formats {
    for storage in [("shared", MTLStorageMode.shared), ("private", MTLStorageMode.private)] {
      for usageName in ["shaderRead+renderTarget"] {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: fmt, width: w, height: h, mipmapped: false)
        d.usage = usageName == "shaderRead+renderTarget" ? [.shaderRead, .renderTarget] : [.shaderRead, .renderTarget, .shaderWrite]
        d.storageMode = storage.1
        guard let tex = dev.makeTexture(descriptor: d), let cb = q.makeCommandBuffer() else { continue }
        var line = "\(cname) \(fname) \(storage.0) \(usageName): "
        // startTask(toRender:...to:at:)
        do {
          let dest = CIRenderDestination(mtlTexture: tex, commandBuffer: cb)
          dest.colorSpace = sRGB
          let task = try ctx.startTask(toRender: img.cropped(to: img.extent), from: img.extent, to: dest, at: .zero)
          try task.waitUntilCompleted()
          line += "startTask=OK"
        } catch { line += "startTask=ERR(\( (error as NSError).code ))" }
        // render(to:commandBuffer:bounds:colorSpace:)
        cb.commit(); cb.waitUntilCompleted()
        let bytes = UnsafeMutableRawPointer.allocate(byteCount: w*h*bpp, alignment: 16)
        if storage.1 == .shared {
          tex.getBytes(bytes, bytesPerRow: w*bpp, from: MTLRegionMake2D(0,0,w,h), mipmapLevel: 0)
          let p = bytes.assumingMemoryBound(to: UInt8.self); var nz = 0
          for i in stride(from: 0, to: w*h*bpp, by: bpp) { if p[i] != 0 || p[i+1] != 0 || p[i+2] != 0 { nz += 1 } }
          line += " startTaskPixels=\(nz)/\(w*h)"
        }
        bytes.deallocate()
        if storage.1 == .shared, let cb2 = q.makeCommandBuffer() {
          ctx.render(img.cropped(to: img.extent), to: tex, commandBuffer: cb2, bounds: CGRect(x: 0, y: 0, width: w, height: h), colorSpace: sRGB)
          cb2.commit(); cb2.waitUntilCompleted()
          let b2 = UnsafeMutableRawPointer.allocate(byteCount: w*h*bpp, alignment: 16)
          tex.getBytes(b2, bytesPerRow: w*bpp, from: MTLRegionMake2D(0,0,w,h), mipmapLevel: 0)
          let p = b2.assumingMemoryBound(to: UInt8.self); var nz = 0
          for i in stride(from: 0, to: w*h*bpp, by: bpp) { if p[i] != 0 || p[i+1] != 0 || p[i+2] != 0 { nz += 1 } }
          line += " renderPixels=\(nz)/\(w*h)"
          b2.deallocate()
        }
        print(line); fflush(stdout)
      }
    }
  }
}
