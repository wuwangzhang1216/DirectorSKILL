import Foundation
import Metal
func stop(_ error: String) -> Never {
    FileHandle.standardError.write(Data((error + "\n").utf8))
    exit(1)
}

guard let device = MTLCreateSystemDefaultDevice() else { stop("This Mac requires Metal.") }
let args=CommandLine.arguments
guard args.count == 6, let w=Int(args[1]), let h=Int(args[2]), let frames=Int(args[5]),
      (16...3840).contains(w), (16...3840).contains(h), (1...2880).contains(frames)
else { stop("Expected width height shot-source look frames.") }
let src=try String(contentsOfFile:args[3],encoding:.utf8)
let finish=try String(contentsOfFile:"finish.metal",encoding:.utf8)
let pre="#include <metal_stdlib>\nusing namespace metal;\n" + (args[4]=="macro" ? "#define MECHANISM\n" : "")
let clock="constant float SHOT_END = \(Double(max(frames-1,1)) / 24.0);\n"
let lib: MTLLibrary
do {
    lib=try device.makeLibrary(source:pre+clock+src+"\n"+finish,options:nil)
} catch {
    stop(error.localizedDescription)
}
func pipeline(_ name:String) throws -> MTLComputePipelineState {
    return try device.makeComputePipelineState(function:lib.makeFunction(name:name)!)
}
let render=try pipeline("trace"), shrink=try pipeline("shrink"), develop=try pipeline("develop")
let queue=device.makeCommandQueue()!
let result=device.makeBuffer(length:w*h*4, options:.storageModeShared)!
let tex:[MTLTexture] = (0...6).map{ i in
    let descriptor=MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.rgba16Float,width:max(1,w>>i),height:max(1,h>>i),mipmapped:false)
    descriptor.storageMode = .private
    descriptor.usage = [.shaderRead,.shaderWrite]
    return device.makeTexture(descriptor:descriptor)!
}
func dispatch(_ encoder:MTLComputeCommandEncoder,_ ps:MTLComputePipelineState,_ dest:MTLTexture){
    encoder.setComputePipelineState(ps)
    let x=ps.threadExecutionWidth
    encoder.dispatchThreads(MTLSizeMake(dest.width,dest.height,1),threadsPerThreadgroup:MTLSizeMake(x,min(8,ps.maxTotalThreadsPerThreadgroup/x),1))
    encoder.endEncoding()
}
while let s=readLine(){
    autoreleasepool{
        let vals=s.split(separator:" ").map{Float($0)!}
        var v=SIMD4<Float>(Float(w),Float(h),vals[0],vals[1])
        let cmd=queue.makeCommandBuffer()!
        let a=cmd.makeComputeCommandEncoder()!
        a.setTexture(tex[0],index:0)
        a.setBytes(&v,length:16,index:0)
        dispatch(a,render,tex[0])
        for i in 1...6{
            let e=cmd.makeComputeCommandEncoder()!
            e.setTexture(tex[i-1],index:0)
            e.setTexture(tex[i],index:1)
            dispatch(e,shrink,tex[i])
        }
        let b=cmd.makeComputeCommandEncoder()!
        for i in 0...6 { b.setTexture(tex[i],index:i) }
        b.setBuffer(result,offset:0,index:0)
        b.setBytes(&v,length:16,index:1)
        dispatch(b,develop,tex[0])
        cmd.commit()
        cmd.waitUntilCompleted()
        if let err=cmd.error {stop(err.localizedDescription)}
        FileHandle.standardOutput.write(Data(bytesNoCopy:result.contents(),count:w*h*4,deallocator:.none))
    }
}
