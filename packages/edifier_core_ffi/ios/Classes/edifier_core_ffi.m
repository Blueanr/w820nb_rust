#import <Foundation/Foundation.h>
#import <AVFoundation/AVFoundation.h>
#import <UIKit/UIKit.h>
#include <dlfcn.h>
#include <stdbool.h>

typedef void (*MRRegisterFn)(dispatch_queue_t queue);
typedef void (*MRGetIsPlayingFn)(dispatch_queue_t queue, void (^block)(Boolean isPlaying));

@protocol W820BKSAssertionProto <NSObject>
- (instancetype)initWithPID:(pid_t)pid
                      flags:(unsigned int)flags
                     reason:(unsigned int)reason
                       name:(NSString *)name
                withHandler:(void (^)(BOOL valid))handler;
- (BOOL)acquire;
- (void)invalidate;
@end

static BOOL g_mrPlaying = NO;
static id<W820BKSAssertionProto> g_assertion = nil;

static void w820_ensure_ios_hooks(void) {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        void *mr = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_LAZY);
        if (mr != NULL) {
            MRRegisterFn reg = (MRRegisterFn)dlsym(mr, "MRMediaRemoteRegisterForNowPlayingNotifications");
            MRGetIsPlayingFn getFn = (MRGetIsPlayingFn)dlsym(mr, "MRMediaRemoteGetNowPlayingApplicationIsPlaying");
            if (reg != NULL) {
                reg(dispatch_get_main_queue());
            }
            if (getFn != NULL) {
                [[NSNotificationCenter defaultCenter] addObserverForName:@"kMRMediaRemoteNowPlayingApplicationIsPlayingDidChangeNotification"
                                                                  object:nil
                                                                   queue:[NSOperationQueue mainQueue]
                                                              usingBlock:^(NSNotification * _Nonnull note) {
                    getFn(dispatch_get_main_queue(), ^(Boolean playing) {
                        g_mrPlaying = (playing != 0);
                    });
                }];
                getFn(dispatch_get_main_queue(), ^(Boolean playing) {
                    g_mrPlaying = (playing != 0);
                });
            }
        }

        dlopen("/System/Library/PrivateFrameworks/BackBoardServices.framework/BackBoardServices", RTLD_LAZY);
        Class cls = NSClassFromString(@"BKSProcessAssertion");
        if (cls != nil) {
            @try {
                id<W820BKSAssertionProto> raw = (id<W820BKSAssertionProto>)[cls alloc];
                id<W820BKSAssertionProto> inst = [raw initWithPID:getpid()
                                                            flags:0x07
                                                           reason:10000
                                                             name:@"com.blueanr.w820nb.keepalive"
                                                      withHandler:^(BOOL valid) {}];
                if (inst != nil) {
                    g_assertion = inst;
                    [inst acquire];
                }
            } @catch (NSException *e) {}
        }
    });
}

bool w820_ios_is_audio_playing(void) {
    w820_ensure_ios_hooks();
    AVAudioSession *session = [AVAudioSession sharedInstance];
    BOOL avPlaying = [session isOtherAudioPlaying] || [session secondaryAudioShouldBeSilencedHint];
    return (avPlaying || g_mrPlaying) ? true : false;
}

extern void w820_register_ios_audio_cb(bool (*cb)(void));

__attribute__((constructor))
static void w820_ios_init_bridge(void) {
    w820_register_ios_audio_cb(w820_ios_is_audio_playing);
}
