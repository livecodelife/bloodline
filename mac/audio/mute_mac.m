// Muting, kept the same everywhere: this window, a headset's own button, and the Mac's input mute.
#import <AVFAudio/AVFAudio.h>
#import <CoreAudio/CoreAudio.h>
#import <MediaPlayer/MediaPlayer.h>
#import <os/log.h>
#import <stdatomic.h>
#include "audio_mac.h"

static _Atomic bool app_muted, device_muted;
static AudioDeviceID watched;
static AudioObjectPropertyListenerBlock listener;
static const AudioObjectPropertyAddress MUTE = {kAudioDevicePropertyMute, kAudioObjectPropertyScopeInput, kAudioObjectPropertyElementMain};

void vc_mute_note(const char *what) {
    static os_log_t log;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ log = os_log_create("local.bloodline", "mute"); });
    os_log(log, "%{public}s", what);
}
static void note(const char *from, bool on) {
    char line[160];
    snprintf(line, sizeof line, "%s: %s", from, on ? "muted" : "unmuted");
    vc_mute_note(line);
}
static bool read_device(AudioDeviceID d) {
    UInt32 v = 0, n = sizeof v;
    return AudioObjectGetPropertyData(d, &MUTE, 0, NULL, &n, &v) == noErr && v != 0;
}

int32_t vc_audio_muted(void) { return atomic_load(&app_muted) || atomic_load(&device_muted); }

// Headsets that do not report a mute button to the Mac may still send play/pause. During a call that
// means mute, so the call is what the Mac shows as playing.
static void show_playing(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        MPNowPlayingInfoCenter *c = MPNowPlayingInfoCenter.defaultCenter;
        if (!watched) { c.nowPlayingInfo = nil; c.playbackState = MPNowPlayingPlaybackStateStopped; return; }
        c.nowPlayingInfo = @{MPMediaItemPropertyTitle: vc_audio_muted() ? @"On a call (muted)" : @"On a call",
                             MPNowPlayingInfoPropertyIsLiveStream: @YES};
        c.playbackState = vc_audio_muted() ? MPNowPlayingPlaybackStatePaused : MPNowPlayingPlaybackStatePlaying;
    });
}
static void changed(void) { vc_audio_drop_heard(); show_playing(); vc_audio_settle(); }
static void take_play_button(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        MPRemoteCommandCenter *c = MPRemoteCommandCenter.sharedCommandCenter;
        for (MPRemoteCommand *k in @[c.togglePlayPauseCommand, c.playCommand, c.pauseCommand])
            [k addTargetWithHandler:^MPRemoteCommandHandlerStatus(MPRemoteCommandEvent *e) {
                (void)e;
                if (!watched) return MPRemoteCommandHandlerStatusNoActionableNowPlayingItem;
                note("play button", !vc_audio_muted());
                vc_audio_mute(!vc_audio_muted());
                return MPRemoteCommandHandlerStatusSuccess;
            }];
    });
}

// Called on the audio queue each time the microphone opens, since the device may be a new one.
void vc_mute_watch(AudioDeviceID input, dispatch_queue_t q) {
    if (listener) {
        AudioObjectRemovePropertyListenerBlock(watched, &MUTE, q, listener);
        [listener release];                 // built without ARC
    }
    listener = nil;
    watched = input;
    atomic_store(&device_muted, input && read_device(input));
    show_playing();
    if (!input) {
        [AVAudioApplication.sharedInstance setInputMuteStateChangeHandler:nil error:nil];
        return;
    }
    if (AudioObjectHasProperty(input, &MUTE)) {
        listener = [^(UInt32 n, const AudioObjectPropertyAddress *p) {
            (void)n; (void)p;
            bool on = read_device(input);
            if (atomic_exchange(&device_muted, on) != on) { note("device", on); changed(); }
        } copy];
        AudioObjectAddPropertyListenerBlock(input, &MUTE, q, listener);
    }
    dispatch_async(dispatch_get_main_queue(), ^{ take_play_button(); });
    NSError *e = nil;
    if (![AVAudioApplication.sharedInstance setInputMuteStateChangeHandler:^BOOL(BOOL on) {
            if (atomic_exchange(&app_muted, on) != on) { note("app or headset", on); changed(); }
            return YES;
        } error:&e]) note(e.localizedDescription.UTF8String ?: "no headset mute", atomic_load(&app_muted));
}

void vc_audio_mute(int32_t on) {
    // Telling the Mac also tells a headset that shows or announces its mute.
    @autoreleasepool { [AVAudioApplication.sharedInstance setInputMuted:on != 0 error:nil]; }
    if (atomic_exchange(&app_muted, on != 0) != (on != 0)) changed();
    if (!on && atomic_load(&device_muted)) {
        UInt32 off = 0;
        AudioObjectSetPropertyData(watched, &MUTE, 0, NULL, sizeof off, &off);
        atomic_store(&device_muted, read_device(watched));
    }
    vc_audio_settle();
}
