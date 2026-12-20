import Foundation

/// Decoded-PCM processor. The render callback never waits for the editor lock.
/// Biquad design: https://www.w3.org/TR/audio-eq-cookbook/
final class EqualizerDSP {
  struct Biquad {
    var b0 = 1.0, b1 = 0.0, b2 = 0.0, a1 = 0.0, a2 = 0.0
    var z1 = 0.0, z2 = 0.0
    var targetB0 = 1.0, targetB1 = 0.0, targetB2 = 0.0, targetA1 = 0.0, targetA2 = 0.0
    var ramp = 0

    mutating func retarget(_ next: Biquad, frames: Int) {
      targetB0 = next.b0; targetB1 = next.b1; targetB2 = next.b2
      targetA1 = next.a1; targetA2 = next.a2
      ramp = max(1, frames)
    }

    static func peak(frequency: Double, gain: Double, q: Double, rate: Double) -> Biquad {
      let w = 2 * Double.pi * min(frequency, rate * 0.45) / rate
      let a = pow(10, gain / 40)
      let alpha = sin(w) / (2 * q)
      let divisor = 1 + alpha / a
      return Biquad(b0: (1 + alpha * a) / divisor, b1: -2 * cos(w) / divisor,
        b2: (1 - alpha * a) / divisor, a1: -2 * cos(w) / divisor,
        a2: (1 - alpha / a) / divisor)
    }

    mutating func process(_ input: Double) -> Double {
      if ramp > 0 {
        let step = 1 / Double(ramp)
        b0 += (targetB0 - b0) * step; b1 += (targetB1 - b1) * step
        b2 += (targetB2 - b2) * step; a1 += (targetA1 - a1) * step
        a2 += (targetA2 - a2) * step
        ramp -= 1
      }
      let value = b0 * input + z1
      z1 = b1 * input - a1 * value + z2
      z2 = b2 * input - a2 * value
      if !value.isFinite { z1 = 0; z2 = 0; return 0 }
      return value
    }
  }


  /// Small Schroeder-style room reverb. Delay buffers are allocated in
  /// prepare(), never in the real-time audio callback.
  private struct Comb {
    var buffer: [Double]
    var index = 0
    var dampingState = 0.0

    init(delaySamples: Int) {
      buffer = Array(repeating: 0, count: max(1, delaySamples))
    }

    mutating func process(
      _ input: Double,
      feedback: Double,
      damping: Double
    ) -> Double {
      let output = buffer[index]
      dampingState = output * (1 - damping) + dampingState * damping
      buffer[index] = input + dampingState * feedback
      index += 1
      if index == buffer.count { index = 0 }
      return output
    }
  }

  private struct Allpass {
    var buffer: [Double]
    var index = 0

    init(delaySamples: Int) {
      buffer = Array(repeating: 0, count: max(1, delaySamples))
    }

    mutating func process(_ input: Double) -> Double {
      let delayed = buffer[index]
      let output = delayed - input
      buffer[index] = input + delayed * 0.5
      index += 1
      if index == buffer.count { index = 0 }
      return output
    }
  }

  let lock = NSLock()
  private(set) var enabled = false
  private var configuration: [String: Any] = [:]
  private var rate = 48000.0
  private var filters = Array(repeating: [Biquad](), count: 8)
  private var inputGain = 1.0
  private var currentInputGain = 1.0
  private var balance = 0.0
  private var compressor = false
  private var limiter = true
  private var threshold = -18.0
  private var ratio = 3.0
  private var attack = 0.0
  private var release = 0.0
  private var reduction = 1.0
  private var limiterGain = 1.0
  private var reverbMix = 0.0
  private var reverbCombs = Array(repeating: [Comb](), count: 8)
  private var reverbAllpasses = Array(repeating: [Allpass](), count: 8)

  func configure(_ data: [String: Any]) {
    lock.lock()
    defer { lock.unlock() }
    configuration = data
    update()
  }

  func prepare(sampleRate: Double) {
    lock.lock()
    defer { lock.unlock() }
    rate = sampleRate
    filters = Array(repeating: [], count: 8)
    // Slight per-channel offsets widen the reflections without delaying dry audio.
    reverbCombs = (0..<8).map { channel in
      [0.0297, 0.0371, 0.0411, 0.0437].map { seconds in
        Comb(delaySamples: Int(rate * seconds) + channel * 17)
      }
    }
    reverbAllpasses = (0..<8).map { channel in
      [0.0050, 0.0017].map { seconds in
        Allpass(delaySamples: Int(rate * seconds) + channel * 11)
      }
    }
    reduction = 1; limiterGain = 1
    update()
    currentInputGain = inputGain
  }

  private func number(_ key: String, _ fallback: Double, _ min: Double, _ max: Double) -> Double {
    guard let value = configuration[key] as? NSNumber, value.doubleValue.isFinite else { return fallback }
    return Swift.min(max, Swift.max(min, value.doubleValue))
  }

  private func update() {
    enabled = configuration["enabled"] as? Bool == true
    guard let gains = configuration["gains"] as? [Double],
      let frequencies = configuration["frequencies"] as? [Double],
      [5, 10, 15, 31].contains(gains.count), frequencies.count == gains.count,
      gains.allSatisfy({ $0.isFinite && abs($0) <= 24 }),
      frequencies.allSatisfy({ $0.isFinite && $0 > 0 }), rate.isFinite && rate > 0
    else { enabled = false; return }
    guard zip(frequencies, frequencies.dropFirst()).allSatisfy({ $0 < $1 }) else {
      enabled = false; return
    }
    let step = pow(frequencies.last! / frequencies.first!, 1 / Double(gains.count - 1))
    let q = sqrt(step) / (step - 1)
    for channel in filters.indices {
      let old = filters[channel]
      filters[channel] = zip(frequencies, gains).enumerated().map { index, band in
        let next = Biquad.peak(frequency: band.0, gain: band.1, q: q, rate: rate)
        guard old.count == gains.count else { return next }
        var filter = old[index]
        filter.retarget(next, frames: Int(rate * 0.005))
        return filter
      }
    }
    inputGain = pow(10, number("inputGain", 0, -48, 12) / 20)
    reverbMix = number("reverb", 0, 0, 100) / 100
    balance = number("balance", 0, -1, 1)
    compressor = configuration["compressor"] as? Bool == true
    limiter = configuration["limiter"] as? Bool != false
    threshold = number("threshold", -18, -60, 0)
    ratio = number("ratio", 3, 1, 20)
    attack = exp(-1 / (rate * number("attack", 10, 1, 100) / 1000))
    release = exp(-1 / (rate * number("release", 150, 20, 1000) / 1000))
  }

  /// Caller holds the lock for one block and supplies an existing frame buffer.
  func processFrame(_ frame: inout [Double], channels: Int) {
    guard enabled, channels > 0, channels <= filters.count, frame.count >= channels else { return }
    currentInputGain += (inputGain - currentInputGain) * min(1, 1 / (rate * 0.005))
    var peak = 0.0
    for channel in 0..<channels {
      var value = frame[channel].isFinite ? frame[channel] * currentInputGain : 0
      for index in filters[channel].indices { value = filters[channel][index].process(value) }
      if reverbMix > 0,
        reverbCombs[channel].count == 4,
        reverbAllpasses[channel].count == 2 {
        var wet = 0.0
        for index in reverbCombs[channel].indices {
          wet += reverbCombs[channel][index].process(
            value * 0.22,
            feedback: 0.76,
            damping: 0.24
          )
        }
        wet *= 0.25
        for index in reverbAllpasses[channel].indices {
          wet = reverbAllpasses[channel][index].process(wet)
        }
        value = value * (1 - reverbMix) + wet * reverbMix
      }
      if channels >= 2 && channel == 0 && balance > 0 { value *= 1 - balance }
      if channels >= 2 && channel == 1 && balance < 0 { value *= 1 + balance }
      frame[channel] = value
      peak = max(peak, abs(value))
    }
    let level = 20 * log10(max(peak, 1e-12))
    let desired = compressor && level > threshold ? pow(10, (threshold - level) * (1 - 1 / ratio) / 20) : 1
    let speed = desired < reduction ? attack : release
    reduction = speed * reduction + (1 - speed) * desired
    let ceiling = pow(10, -0.5 / 20)
    let wanted = limiter ? min(1, ceiling / max(peak * reduction, 1e-12)) : 1
    if wanted < limiterGain { limiterGain = wanted }
    else { limiterGain += (wanted - limiterGain) * min(1, 1 / (rate * 0.06)) }
    for channel in 0..<channels { frame[channel] *= reduction * limiterGain }
  }
}
