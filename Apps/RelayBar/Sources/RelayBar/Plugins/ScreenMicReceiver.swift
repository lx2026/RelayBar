import AudioToolbox
import CoreAudio
import Darwin
import Foundation

extension MicFormat {
    func pcm(channels: UInt32 = 1) -> AudioStreamBasicDescription {
        AudioStreamBasicDescription(mSampleRate: Double(rate), mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kLinearPCMFormatFlagIsSignedInteger | kLinearPCMFormatFlagIsPacked,
            mBytesPerPacket: channels * 2, mFramesPerPacket: 1, mBytesPerFrame: channels * 2,
            mChannelsPerFrame: channels, mBitsPerChannel: 16, mReserved: 0)
    }
}

private func statusOK(_ status: OSStatus) throws {
    guard status == noErr else { throw MicFailure.device }
}

/// Bind an output-only HAL unit to a specific virtual device ID. The system
/// default and the remote Mac's microphone are never selected, even on removal.
private final class VirtualMicOutput {
    let device: AudioDeviceID
    let samples: MicSamples
    private let unit: AudioUnit

    static func deviceID() throws -> AudioDeviceID {
        var uid = "BlackHole2ch_UID" as CFString
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyTranslateUIDToDevice,
            mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var result = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout.size(ofValue: result))
        try withUnsafePointer(to: &uid) { key in
            try statusOK(AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address,
                UInt32(MemoryLayout<CFString>.size), key, &size, &result))
        }
        guard result != kAudioObjectUnknown else { throw MicFailure.device }
        return result
    }

    private static func read<T>(_ device: AudioDeviceID, _ selector: AudioObjectPropertySelector,
                                _ value: inout T) throws {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var size = UInt32(MemoryLayout<T>.size)
        try withUnsafeMutableBytes(of: &value) { bytes in
            try statusOK(AudioObjectGetPropertyData(device, &address, 0, nil, &size, bytes.baseAddress!))
        }
    }

    private static func format(_ device: AudioDeviceID) throws -> MicFormat {
        var transport: UInt32 = 0, alive: UInt32 = 0
        var rate: Double = 0
        try read(device, kAudioDevicePropertyTransportType, &transport)
        try read(device, kAudioDevicePropertyDeviceIsAlive, &alive)
        try read(device, kAudioDevicePropertyNominalSampleRate, &rate)
        guard transport == kAudioDeviceTransportTypeVirtual, alive == 1, let hz = Int(exactly: rate),
              let format = MicFormat(hz) else { throw MicFailure.device }
        return format
    }

    init() throws {
        let id = try Self.deviceID()
        device = id
        samples = MicSamples(format: try Self.format(id))
        var description = AudioComponentDescription(componentType: kAudioUnitType_Output,
            componentSubType: kAudioUnitSubType_HALOutput, componentManufacturer: kAudioUnitManufacturer_Apple,
            componentFlags: 0, componentFlagsMask: 0)
        var instance: AudioUnit?
        guard let component = AudioComponentFindNext(nil, &description),
              AudioComponentInstanceNew(component, &instance) == noErr, let instance else {
            throw MicFailure.device
        }
        unit = instance
    }

    deinit {
        AudioOutputUnitStop(unit)
        AudioUnitUninitialize(unit)
        AudioComponentInstanceDispose(unit)
    }

    private func set<T>(_ property: AudioUnitPropertyID, _ scope: AudioUnitScope, _ bus: UInt32, _ value: T) throws {
        try withUnsafeBytes(of: value) { bytes in
            try statusOK(AudioUnitSetProperty(unit, property, scope, bus, bytes.baseAddress!, UInt32(bytes.count)))
        }
    }

    func ready() -> Bool {
        var bound = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout.size(ofValue: bound))
        return AudioUnitGetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0,
                                    &bound, &size) == noErr && bound == device
            && (try? Self.deviceID()) == device && (try? Self.format(device)) == samples.format
    }

    func start() throws {
        try set(kAudioOutputUnitProperty_EnableIO, kAudioUnitScope_Input, 1, UInt32(0))
        try set(kAudioOutputUnitProperty_EnableIO, kAudioUnitScope_Output, 0, UInt32(1))
        try set(kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, device)
        try set(kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, 0, samples.format.pcm(channels: 2))
        let render = AURenderCallbackStruct(inputProc: { context, _, _, _, frames, data in
            guard let data, data.pointee.mNumberBuffers == 1,
                  let address = data.pointee.mBuffers.mData,
                  data.pointee.mBuffers.mDataByteSize >= frames * 4 else { return kAudio_ParamError }
            let samples = Unmanaged<MicSamples>.fromOpaque(context).takeUnretainedValue()
            samples.render(UnsafeMutableBufferPointer(start: address.assumingMemoryBound(to: Int16.self),
                                                      count: Int(frames) * 2), channels: 2)
            return noErr
        }, inputProcRefCon: Unmanaged.passUnretained(samples).toOpaque())
        try set(kAudioUnitProperty_SetRenderCallback, kAudioUnitScope_Input, 0, render)
        try statusOK(AudioUnitInitialize(unit))
        guard ready() else { throw MicFailure.device }
        try statusOK(AudioOutputUnitStart(unit))
        let end = ContinuousClock.now + .seconds(2)
        while samples.progress.callbacks == 0 {
            guard ContinuousClock.now < end else { throw MicFailure.device }
            Thread.sleep(forTimeInterval: 0.01)
        }
    }
}

extension MicReceiver {
    static let argument = "--receive-screen-microphone"

    private static var atConsole: Bool {
        var info = stat()
        return getuid() != 0 && stat("/dev/console", &info) == 0 && info.st_uid == getuid()
    }

    static func run() -> Int32 {
        let receiver = MicReceiver(input: STDIN_FILENO, output: STDOUT_FILENO)
        _ = fcntl(STDOUT_FILENO, F_SETNOSIGPIPE, 1)
        guard atConsole else { try? receiver.send("NO_CONSOLE"); return 1 }
        let lock = FileManager.default.temporaryDirectory.appendingPathComponent("com.lx2026.RelayBar.mic.lock")
        let descriptor = open(lock.path, O_WRONLY | O_CREAT | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard descriptor >= 0 else { return 1 }
        defer { close(descriptor) }
        guard flock(descriptor, LOCK_EX | LOCK_NB) == 0 else { try? receiver.send("IN_USE"); return 1 }
        let output: VirtualMicOutput
        do {
            output = try VirtualMicOutput()
            try output.start()
        } catch {
            try? receiver.send("NO_INPUT")
            return 1
        }
        do {
            try receiver.receive(user: NSUserName(), samples: output.samples) { atConsole && output.ready() }
            return 0
        } catch {
            return 1
        }
    }
}
