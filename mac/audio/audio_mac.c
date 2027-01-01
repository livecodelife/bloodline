#include "audio_mac.h"
#include <AudioToolbox/AudioToolbox.h>
#include <CoreAudio/CoreAudio.h>
#include <dispatch/dispatch.h>
#include <stdatomic.h>
#include <math.h>
#include <os/lock.h>
#include <string.h>

typedef struct { float *data; size_t cap, head, used; os_unfair_lock lock; } Ring;
static float mic_data[VC_RATE * 90], voice_data[VC_RATE * 300];
static Ring mic = {mic_data, VC_RATE * 90, 0, 0, OS_UNFAIR_LOCK_INIT};
static Ring voice = {voice_data, VC_RATE * 300, 0, 0, OS_UNFAIR_LOCK_INIT};

static size_t put(Ring *r, const float *x, size_t n) {
    os_unfair_lock_lock(&r->lock);
    size_t room = r->cap - r->used, k = n < room ? n : room;
    for (size_t i = 0; i < k; i++) r->data[(r->head + r->used + i) % r->cap] = x[i];
    r->used += k;
    os_unfair_lock_unlock(&r->lock);
    return k;
}
static size_t take(Ring *r, float *x, size_t n) {
    os_unfair_lock_lock(&r->lock);
    size_t k = n < r->used ? n : r->used;
    for (size_t i = 0; i < k; i++) x[i] = r->data[(r->head + i) % r->cap];
    r->head = (r->head + k) % r->cap;
    r->used -= k;
    os_unfair_lock_unlock(&r->lock);
    return k;
}
static size_t used(Ring *r) {
    os_unfair_lock_lock(&r->lock);
    size_t n = r->used;
    os_unfair_lock_unlock(&r->lock);
    return n;
}
static void clear(Ring *r) {
    os_unfair_lock_lock(&r->lock);
    r->used = 0;
    os_unfair_lock_unlock(&r->lock);
}

static AudioUnit unit;
static uint32_t want_in, want_out;
static int32_t want_cancel;
static float scratch[8192];
static _Atomic float volume = 0.5f, loudness;

static OSStatus on_mic(void *ctx, AudioUnitRenderActionFlags *flags, const AudioTimeStamp *at,
                       UInt32 bus, UInt32 n, AudioBufferList *unused) {
    (void)ctx; (void)bus; (void)unused;
    if (n > 8192) return noErr;
    AudioBufferList b = {1, {{1, n * (UInt32)sizeof(float), scratch}}};
    OSStatus s = AudioUnitRender(unit, flags, at, 1, n, &b);
    if (s == noErr && !vc_audio_muted()) put(&mic, scratch, n);
    return s;
}
static OSStatus on_voice(void *ctx, AudioUnitRenderActionFlags *flags, const AudioTimeStamp *at,
                         UInt32 bus, UInt32 n, AudioBufferList *out) {
    (void)ctx; (void)at; (void)bus; (void)flags;
    float *x = out->mBuffers[0].mData;
    size_t k = take(&voice, x, n);
    float g = atomic_load(&volume);
    float e = 0;
    for (size_t i = 0; i < k; i++) { e += x[i] * x[i]; x[i] *= g; }
    atomic_store(&loudness, n ? sqrtf(e / (float)n) : 0);
    // Between sentences, noise far too quiet to hear: wireless headphones that get pure silence
    // go to sleep and fade the next words in.
    static uint32_t seed = 1;
    for (size_t i = k; i < n; i++) {
        seed = seed * 1664525u + 1013904223u;
        x[i] = ((float)(seed >> 16) / 32768.0f - 1.0f) * 0.00005f;
    }
    return noErr;
}

static uint32_t current(AudioObjectPropertySelector which) {
    AudioObjectPropertyAddress a = {which, kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain};
    AudioDeviceID d = 0;
    UInt32 n = sizeof d;
    AudioObjectGetPropertyData(kAudioObjectSystemObject, &a, 0, NULL, &n, &d);
    return d;
}

static void teardown(void) {
    if (!unit) return;
    AudioOutputUnitStop(unit);
    AudioUnitUninitialize(unit);
    AudioComponentInstanceDispose(unit);
    unit = NULL;
}

#define TRY(call) do { OSStatus s_ = (call); if (s_ != noErr) { teardown(); return s_; } } while (0)
static dispatch_queue_t queue(void);
static OSStatus build(void) {
    teardown();
    AudioComponentDescription what = {kAudioUnitType_Output, kAudioUnitSubType_VoiceProcessingIO,
                                      kAudioUnitManufacturer_Apple, 0, 0};
    AudioComponent found = AudioComponentFindNext(NULL, &what);
    if (!found) return kAudioUnitErr_InvalidElement;
    TRY(AudioComponentInstanceNew(found, &unit));
    AudioDeviceID in = want_in ? want_in : current(kAudioHardwarePropertyDefaultInputDevice);
    AudioDeviceID out = want_out ? want_out : current(kAudioHardwarePropertyDefaultOutputDevice);
    TRY(AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 1, &in, sizeof in));
    TRY(AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &out, sizeof out));
    AudioStreamBasicDescription f = {VC_RATE, kAudioFormatLinearPCM,
        kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked | kAudioFormatFlagIsNonInterleaved, 4, 1, 4, 1, 32, 0};
    TRY(AudioUnitSetProperty(unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Output, 1, &f, sizeof f));
    TRY(AudioUnitSetProperty(unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, 0, &f, sizeof f));
    AURenderCallbackStruct m = {on_mic, NULL}, v = {on_voice, NULL};
    TRY(AudioUnitSetProperty(unit, kAudioOutputUnitProperty_SetInputCallback, kAudioUnitScope_Global, 0, &m, sizeof m));
    TRY(AudioUnitSetProperty(unit, kAudioUnitProperty_SetRenderCallback, kAudioUnitScope_Input, 0, &v, sizeof v));
    UInt32 bypass = !want_cancel;
    TRY(AudioUnitSetProperty(unit, kAUVoiceIOProperty_BypassVoiceProcessing, kAudioUnitScope_Global, 0, &bypass, sizeof bypass));
    // Leave the person's music and videos close to their own volume.
    AUVoiceIOOtherAudioDuckingConfiguration duck = {false, kAUVoiceIOOtherAudioDuckingLevelMin};
    AudioUnitSetProperty(unit, kAUVoiceIOProperty_OtherAudioDuckingConfiguration, kAudioUnitScope_Global, 0, &duck, sizeof duck);
    TRY(AudioUnitInitialize(unit));
    TRY(AudioOutputUnitStart(unit));
    vc_mute_watch(in, queue());
    return noErr;
}

// The system's own output unit, which moves to a newly picked device by itself.
static OSStatus build_speaker(void) {
    teardown();
    AudioComponentDescription what = {kAudioUnitType_Output, kAudioUnitSubType_DefaultOutput,
                                      kAudioUnitManufacturer_Apple, 0, 0};
    AudioComponent found = AudioComponentFindNext(NULL, &what);
    if (!found) return kAudioUnitErr_InvalidElement;
    TRY(AudioComponentInstanceNew(found, &unit));
    AudioStreamBasicDescription f = {VC_RATE, kAudioFormatLinearPCM,
        kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked | kAudioFormatFlagIsNonInterleaved, 4, 1, 4, 1, 32, 0};
    TRY(AudioUnitSetProperty(unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, 0, &f, sizeof f));
    AURenderCallbackStruct v = {on_voice, NULL};
    TRY(AudioUnitSetProperty(unit, kAudioUnitProperty_SetRenderCallback, kAudioUnitScope_Input, 0, &v, sizeof v));
    TRY(AudioUnitInitialize(unit));
    TRY(AudioOutputUnitStart(unit));
    return noErr;
}

// A Bluetooth headset sends its button presses only while its microphone is closed. So muting closes
// the microphone, which lets the button unmute, and leaves the headset in its better-sounding mode.
static bool on_call, resting;
static bool bluetooth(AudioDeviceID d) {
    AudioObjectPropertyAddress a = {kAudioDevicePropertyTransportType, kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain};
    UInt32 t = 0, n = sizeof t;
    AudioObjectGetPropertyData(d, &a, 0, NULL, &n, &t);
    return t == kAudioDeviceTransportTypeBluetooth;
}
static bool should_rest(void) {
    return vc_audio_muted() && bluetooth(want_in ? want_in : current(kAudioHardwarePropertyDefaultInputDevice));
}
static OSStatus open_call(void) {
    resting = should_rest();
    vc_mute_note(resting ? "microphone closed" : "microphone open");
    if (!resting) return build();
    OSStatus s = build_speaker();
    if (s == noErr) vc_mute_watch(want_in ? want_in : current(kAudioHardwarePropertyDefaultInputDevice), queue());
    return s;
}
static void settle(int tries) {
    if (!on_call || (unit && resting == should_rest())) return;
    // The headset can be between modes for a moment.
    if (open_call() != noErr && tries > 0)
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 500 * NSEC_PER_MSEC), queue(), ^{ settle(tries - 1); });
}
void vc_audio_settle(void) { dispatch_async(queue(), ^{ settle(6); }); }

// Device changes arrive on this queue, and so does everything else that touches the unit.
static dispatch_queue_t queue(void) {
    static dispatch_queue_t q;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ q = dispatch_queue_create("voice-call.audio", DISPATCH_QUEUE_SERIAL); });
    return q;
}
static void follow(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        AudioObjectPropertySelector which[] = {kAudioHardwarePropertyDefaultInputDevice, kAudioHardwarePropertyDefaultOutputDevice};
        for (int i = 0; i < 2; i++) {
            AudioObjectPropertyAddress a = {which[i], kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain};
            AudioObjectAddPropertyListenerBlock(kAudioObjectSystemObject, &a, queue(),
                ^(UInt32 n, const AudioObjectPropertyAddress *p) { (void)n; (void)p; if (on_call && open_call() != noErr) settle(6); });
        }
    });
}

int32_t vc_audio_start(uint32_t input, uint32_t output, int32_t cancel_echo) {
    __block OSStatus s;
    dispatch_sync(queue(), ^{
        want_in = input; want_out = output; want_cancel = cancel_echo;
        clear(&mic); clear(&voice);
        s = open_call();
        on_call = s == noErr;
    });
    if (s == noErr) follow();
    return s;
}
int32_t vc_audio_start_speaker(void) {
    __block OSStatus s;
    dispatch_sync(queue(), ^{ clear(&voice); s = build_speaker(); });
    return s;
}
void vc_audio_stop(void) { dispatch_sync(queue(), ^{ on_call = false; teardown(); vc_mute_watch(0, queue()); }); clear(&voice); }
void vc_audio_drop_heard(void) { clear(&mic); }
size_t vc_audio_read(float *out, size_t cap) { return take(&mic, out, cap); }
size_t vc_audio_play(const float *pcm, size_t n) { return put(&voice, pcm, n); }
size_t vc_audio_queued(void) { return used(&voice); }
float vc_audio_loudness(void) { return atomic_load(&loudness); }
void vc_audio_volume(float gain) { atomic_store(&volume, gain); }
void vc_audio_flush(void) { clear(&voice); }
