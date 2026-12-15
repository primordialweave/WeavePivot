// WeaveMediaRemoteBridge.m
// Isolated direct-distribution MediaRemote adapter for WeavePivot Qingyin (`ADR-032`).
//
// Loaded strictly on demand via Apple-signed `/usr/bin/perl` (`DynaLoader::dl_load_file`)
// from `WeavePivot.app/Contents/Frameworks/libWeaveMediaRemoteBridge.dylib`.
// Zero compile-time link to private frameworks; zero third-party dependencies;
// automatic teardown on parent-process exit (`DISPATCH_PROC_EXIT`) or stdin EOF.

#import <Foundation/Foundation.h>
#import <dlfcn.h>
#import <errno.h>
#import <fcntl.h>
#import <signal.h>
#import <stdint.h>
#import <stdio.h>
#import <stdlib.h>
#import <string.h>
#import <unistd.h>

typedef void (*MRGetNowPlayingInfoFn)(dispatch_queue_t queue, void (^completion)(CFDictionaryRef info));
typedef void (*MRGetIsPlayingFn)(dispatch_queue_t queue, void (^completion)(Boolean isPlaying));
typedef void (*MRGetNowPlayingClientFn)(dispatch_queue_t queue, void (^completion)(CFTypeRef client));
typedef CFStringRef (*MRClientGetStringFn)(CFTypeRef client);
typedef void (*MRRegisterNotificationsFn)(dispatch_queue_t queue);
typedef void (*MRUnregisterNotificationsFn)(void);
typedef Boolean (*MRSendCommandFn)(uint32_t command, CFDictionaryRef options);
typedef void (*MRSetElapsedTimeFn)(double elapsedTime);

typedef struct {
    void *handle;
    MRGetNowPlayingInfoFn getInfo;
    MRGetIsPlayingFn getIsPlaying;
    MRGetNowPlayingClientFn getClient;
    MRClientGetStringFn clientBundleID;
    MRClientGetStringFn clientDisplayName;
    MRRegisterNotificationsFn registerNotifs;
    MRUnregisterNotificationsFn unregisterNotifs;
    MRSendCommandFn sendCommand;
    MRSetElapsedTimeFn setElapsedTime;
    NSString *keyTitle;
    NSString *keyArtist;
    NSString *keyAlbum;
    NSString *keyDuration;
    NSString *keyElapsedTime;
    NSString *keyPlaybackRate;
    NSString *keyTimestamp;
    NSString *keyArtworkData;
    NSString *notifInfoChanged;
    NSString *notifIsPlayingChanged;
    NSString *notifAppChanged;
    NSString *optRepeatMode;
    NSString *optShuffleMode;
} WPMediaRemoteAPI;

static WPMediaRemoteAPI gAPI;
static BOOL gStreamRegistered = NO;
static BOOL gPendingCoalescedEmit = NO;
static NSString *gLastSentArtworkHash = nil;
static dispatch_source_t gParentExitSource = nil;
static dispatch_source_t gStdinReadSource = nil;
static const NSUInteger kMaxArtworkBytes = 4 * 1024 * 1024; // 4 MiB safety cap
static const NSUInteger kMaxStdinLineBytes = 16 * 1024;     // 16 KiB max command line length
static const int64_t kSnapshotTimeoutMs = 2500;             // 2.5s watchdog if mediaremoted stalls

static NSString *load_cfstring_symbol(void *handle, const char *name, NSString *fallback) {
    CFStringRef *sym = (CFStringRef *)dlsym(handle, name);
    if (sym && *sym) {
        return (__bridge NSString *)(*sym);
    }
    return fallback;
}

static BOOL load_mediaremote_api(void) {
    gAPI = (WPMediaRemoteAPI){0};
    void *handle = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_LAZY);
    if (!handle) {
        return NO;
    }
    gAPI.handle = handle;
    gAPI.getInfo = (MRGetNowPlayingInfoFn)dlsym(handle, "MRMediaRemoteGetNowPlayingInfo");
    gAPI.getIsPlaying = (MRGetIsPlayingFn)dlsym(handle, "MRMediaRemoteGetNowPlayingApplicationIsPlaying");
    gAPI.getClient = (MRGetNowPlayingClientFn)dlsym(handle, "MRMediaRemoteGetNowPlayingClient");
    gAPI.clientBundleID = (MRClientGetStringFn)dlsym(handle, "MRNowPlayingClientGetBundleIdentifier");
    gAPI.clientDisplayName = (MRClientGetStringFn)dlsym(handle, "MRNowPlayingClientGetDisplayName");
    gAPI.registerNotifs = (MRRegisterNotificationsFn)dlsym(handle, "MRMediaRemoteRegisterForNowPlayingNotifications");
    gAPI.unregisterNotifs = (MRUnregisterNotificationsFn)dlsym(handle, "MRMediaRemoteUnregisterForNowPlayingNotifications");
    gAPI.sendCommand = (MRSendCommandFn)dlsym(handle, "MRMediaRemoteSendCommand");
    gAPI.setElapsedTime = (MRSetElapsedTimeFn)dlsym(handle, "MRMediaRemoteSetElapsedTime");

    gAPI.keyTitle = load_cfstring_symbol(handle, "kMRMediaRemoteNowPlayingInfoTitle", @"kMRMediaRemoteNowPlayingInfoTitle");
    gAPI.keyArtist = load_cfstring_symbol(handle, "kMRMediaRemoteNowPlayingInfoArtist", @"kMRMediaRemoteNowPlayingInfoArtist");
    gAPI.keyAlbum = load_cfstring_symbol(handle, "kMRMediaRemoteNowPlayingInfoAlbum", @"kMRMediaRemoteNowPlayingInfoAlbum");
    gAPI.keyDuration = load_cfstring_symbol(handle, "kMRMediaRemoteNowPlayingInfoDuration", @"kMRMediaRemoteNowPlayingInfoDuration");
    gAPI.keyElapsedTime = load_cfstring_symbol(handle, "kMRMediaRemoteNowPlayingInfoElapsedTime", @"kMRMediaRemoteNowPlayingInfoElapsedTime");
    gAPI.keyPlaybackRate = load_cfstring_symbol(handle, "kMRMediaRemoteNowPlayingInfoPlaybackRate", @"kMRMediaRemoteNowPlayingInfoPlaybackRate");
    gAPI.keyTimestamp = load_cfstring_symbol(handle, "kMRMediaRemoteNowPlayingInfoTimestamp", @"kMRMediaRemoteNowPlayingInfoTimestamp");
    gAPI.keyArtworkData = load_cfstring_symbol(handle, "kMRMediaRemoteNowPlayingInfoArtworkData", @"kMRMediaRemoteNowPlayingInfoArtworkData");

    gAPI.notifInfoChanged = load_cfstring_symbol(handle, "kMRMediaRemoteNowPlayingInfoDidChangeNotification", @"kMRMediaRemoteNowPlayingInfoDidChangeNotification");
    gAPI.notifIsPlayingChanged = load_cfstring_symbol(handle, "kMRMediaRemoteNowPlayingApplicationIsPlayingDidChangeNotification", @"kMRMediaRemoteNowPlayingApplicationIsPlayingDidChangeNotification");
    gAPI.notifAppChanged = load_cfstring_symbol(handle, "kMRMediaRemoteNowPlayingApplicationDidChangeNotification", @"kMRMediaRemoteNowPlayingApplicationDidChangeNotification");
    gAPI.optRepeatMode = load_cfstring_symbol(handle, "kMRMediaRemoteOptionRepeatMode", @"kMRMediaRemoteOptionRepeatMode");
    gAPI.optShuffleMode = load_cfstring_symbol(handle, "kMRMediaRemoteOptionShuffleMode", @"kMRMediaRemoteOptionShuffleMode");

    return (gAPI.getInfo != NULL && gAPI.getIsPlaying != NULL);
}

static void write_json_line(NSDictionary *dict) {
    NSError *err = nil;
    NSData *json = [NSJSONSerialization dataWithJSONObject:dict options:0 error:&err];
    if (!json || err) {
        return;
    }
    fwrite(json.bytes, 1, json.length, stdout);
    fputc('\n', stdout);
    fflush(stdout);
}

static NSString *hash_artwork_data(NSData *data) {
    const uint8_t *bytes = (const uint8_t *)data.bytes;
    NSUInteger len = data.length;
    uint64_t hash = 14695981039346656037ULL;
    for (NSUInteger i = 0; i < len; i++) {
        hash ^= (uint64_t)bytes[i];
        hash *= 1099511628211ULL;
    }
    return [NSString stringWithFormat:@"fnv1a64:%016llx:%lu", (unsigned long long)hash, (unsigned long)len];
}

static void shutdown_cleanly(int exitCode) {
    if (gStreamRegistered && gAPI.unregisterNotifs) {
        gStreamRegistered = NO;
        gAPI.unregisterNotifs();
    }
    fflush(stdout);
    _exit(exitCode);
}

static void emit_snapshot_async(BOOL forceArtwork, void (^completion)(void)) {
    dispatch_queue_t q = dispatch_get_main_queue();
    dispatch_group_t group = dispatch_group_create();

    __block NSDictionary *capturedInfo = nil;
    __block BOOL capturedIsPlaying = NO;
    __block NSString *capturedBundleID = @"";
    __block NSString *capturedAppName = @"";
    __block BOOL completed = NO;

    dispatch_group_enter(group);
    gAPI.getInfo(q, ^(CFDictionaryRef info) {
        if (info) {
            capturedInfo = [(__bridge NSDictionary *)info copy];
        }
        dispatch_group_leave(group);
    });

    dispatch_group_enter(group);
    gAPI.getIsPlaying(q, ^(Boolean isPlaying) {
        capturedIsPlaying = isPlaying ? YES : NO;
        dispatch_group_leave(group);
    });

    if (gAPI.getClient) {
        dispatch_group_enter(group);
        gAPI.getClient(q, ^(CFTypeRef client) {
            if (client) {
                if (gAPI.clientBundleID) {
                    CFStringRef bid = gAPI.clientBundleID(client);
                    if (bid) capturedBundleID = [(__bridge NSString *)bid copy];
                }
                if (gAPI.clientDisplayName) {
                    CFStringRef name = gAPI.clientDisplayName(client);
                    if (name) capturedAppName = [(__bridge NSString *)name copy];
                }
            }
            dispatch_group_leave(group);
        });
    }

    void (^emitOnce)(BOOL timedOut) = ^(BOOL timedOut) {
        if (completed) {
            return;
        }
        completed = YES;

        NSMutableDictionary *out = [NSMutableDictionary dictionary];
        double nowEpoch = [[NSDate date] timeIntervalSince1970];
        BOOL hasInfo = (capturedInfo != nil && capturedInfo.count > 0);

        out[@"type"] = @"snapshot";
        out[@"ok"] = @YES;
        if (timedOut) {
            out[@"timedOut"] = @YES;
        }
        out[@"hasInfo"] = @(hasInfo);
        out[@"infoKeyCount"] = @(capturedInfo ? capturedInfo.count : 0);
        out[@"isPlaying"] = @(capturedIsPlaying);
        out[@"bundleIdentifier"] = capturedBundleID ?: @"";
        out[@"appName"] = capturedAppName ?: @"";
        out[@"emittedAtEpoch"] = @(nowEpoch);

        if (hasInfo) {
            id title = capturedInfo[gAPI.keyTitle];
            id artist = capturedInfo[gAPI.keyArtist];
            id album = capturedInfo[gAPI.keyAlbum];
            id duration = capturedInfo[gAPI.keyDuration];
            id elapsed = capturedInfo[gAPI.keyElapsedTime];
            id rate = capturedInfo[gAPI.keyPlaybackRate];
            id timestamp = capturedInfo[gAPI.keyTimestamp];
            id artwork = capturedInfo[gAPI.keyArtworkData];

            if ([title isKindOfClass:[NSString class]]) out[@"title"] = title;
            if ([artist isKindOfClass:[NSString class]]) out[@"artist"] = artist;
            if ([album isKindOfClass:[NSString class]]) out[@"album"] = album;
            if ([duration isKindOfClass:[NSNumber class]]) {
                double d = [duration doubleValue];
                if (isfinite(d) && d > 0) out[@"duration"] = @(d);
            }
            if ([elapsed isKindOfClass:[NSNumber class]]) {
                double e = [elapsed doubleValue];
                if (isfinite(e) && e >= 0) out[@"elapsedTime"] = @(e);
            }
            if ([rate isKindOfClass:[NSNumber class]]) {
                double r = [rate doubleValue];
                if (isfinite(r) && r >= 0) out[@"playbackRate"] = @(r);
            }
            if ([timestamp isKindOfClass:[NSDate class]]) {
                double ts = [(NSDate *)timestamp timeIntervalSince1970];
                if (isfinite(ts)) out[@"timestampEpoch"] = @(ts);
            }
            if ([artwork isKindOfClass:[NSData class]]) {
                NSData *artData = (NSData *)artwork;
                out[@"artworkByteCount"] = @(artData.length);
                if (artData.length > 0 && artData.length <= kMaxArtworkBytes) {
                    NSString *artHash = hash_artwork_data(artData);
                    out[@"artworkHash"] = artHash;
                    if (forceArtwork || !gLastSentArtworkHash || ![artHash isEqualToString:gLastSentArtworkHash]) {
                        gLastSentArtworkHash = artHash;
                        out[@"artworkBase64"] = [artData base64EncodedStringWithOptions:0];
                    }
                } else if (artData.length == 0) {
                    gLastSentArtworkHash = nil;
                }
            } else {
                out[@"artworkByteCount"] = @0;
                gLastSentArtworkHash = nil;
            }
        } else {
            out[@"artworkByteCount"] = @0;
            gLastSentArtworkHash = nil;
        }

        write_json_line(out);
        if (completion) {
            completion();
        }
    };

    dispatch_group_notify(group, q, ^{
        emitOnce(NO);
    });

    dispatch_after(
        dispatch_time(DISPATCH_TIME_NOW, kSnapshotTimeoutMs * NSEC_PER_MSEC),
        q,
        ^{
            emitOnce(YES);
        }
    );
}

static void schedule_coalesced_emit(int64_t delayMs, BOOL forceArtwork) {
    if (gPendingCoalescedEmit && !forceArtwork) {
        return;
    }
    gPendingCoalescedEmit = YES;
    dispatch_after(
        dispatch_time(DISPATCH_TIME_NOW, delayMs * NSEC_PER_MSEC),
        dispatch_get_main_queue(),
        ^{
            gPendingCoalescedEmit = NO;
            emit_snapshot_async(forceArtwork, nil);
        }
    );
}

static BOOL parse_command_code(NSString *cmd, uint32_t *outCode) {
    NSString *lower = [[cmd stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] lowercaseString];
    if ([lower isEqualToString:@"play"]) { *outCode = 0; return YES; }
    if ([lower isEqualToString:@"pause"]) { *outCode = 1; return YES; }
    if ([lower isEqualToString:@"toggle"] || [lower isEqualToString:@"playpause"]) { *outCode = 2; return YES; }
    if ([lower isEqualToString:@"stop"]) { *outCode = 3; return YES; }
    if ([lower isEqualToString:@"next"]) { *outCode = 4; return YES; }
    if ([lower isEqualToString:@"previous"] || [lower isEqualToString:@"prev"]) { *outCode = 5; return YES; }
    return NO;
}

static BOOL execute_send_command(NSString *cmdName) {
    uint32_t code = 2;
    if (!gAPI.sendCommand || !parse_command_code(cmdName, &code)) {
        write_json_line(@{
            @"type": @"ack",
            @"op": @"send",
            @"command": cmdName ?: @"",
            @"accepted": @NO,
            @"ok": @NO
        });
        return NO;
    }
    Boolean ok = gAPI.sendCommand(code, nil);
    write_json_line(@{
        @"type": @"ack",
        @"op": @"send",
        @"command": cmdName ?: @"",
        @"accepted": @(ok ? YES : NO),
        @"ok": @YES
    });
    return ok ? YES : NO;
}

static BOOL execute_seek_command(NSString *arg) {
    if (!gAPI.setElapsedTime || arg.length == 0) {
        write_json_line(@{
            @"type": @"ack",
            @"op": @"seek",
            @"accepted": @NO,
            @"ok": @NO
        });
        return NO;
    }
    double seconds = [arg doubleValue];
    if (!isfinite(seconds) || seconds < 0) {
        seconds = 0;
    }
    gAPI.setElapsedTime(seconds);
    write_json_line(@{
        @"type": @"ack",
        @"op": @"seek",
        @"seconds": @(seconds),
        @"accepted": @YES,
        @"ok": @YES
    });
    return YES;
}

static BOOL execute_setmode_command(NSString *mode) {
    if (!gAPI.sendCommand || mode.length == 0) {
        write_json_line(@{
            @"type": @"ack",
            @"op": @"setmode",
            @"mode": mode ?: @"",
            @"accepted": @NO,
            @"ok": @NO
        });
        return NO;
    }
    // MPShuffleType: 0 = off, 1 = items; MPRepeatType: 0 = off, 1 = one, 2 = all.
    // MRCommand: 25 = kMRChangeRepeatMode, 26 = kMRChangeShuffleMode.
    int shuffleVal = -1;
    int repeatVal = -1;
    if ([mode isEqualToString:@"shuffle"]) {
        shuffleVal = 1;
        repeatVal = 2;
    } else if ([mode isEqualToString:@"sequential"]) {
        shuffleVal = 0;
        repeatVal = 0;
    } else if ([mode isEqualToString:@"repeatAll"]) {
        shuffleVal = 0;
        repeatVal = 2;
    } else if ([mode isEqualToString:@"repeatOne"]) {
        shuffleVal = 0;
        repeatVal = 1;
    } else {
        write_json_line(@{
            @"type": @"ack",
            @"op": @"setmode",
            @"mode": mode,
            @"accepted": @NO,
            @"ok": @NO
        });
        return NO;
    }
    NSString *shuffleKey = gAPI.optShuffleMode ?: @"kMRMediaRemoteOptionShuffleMode";
    NSString *repeatKey = gAPI.optRepeatMode ?: @"kMRMediaRemoteOptionRepeatMode";
    NSDictionary *shuffleOpts = @{ shuffleKey: @(shuffleVal) };
    NSDictionary *repeatOpts = @{ repeatKey: @(repeatVal) };
    Boolean shuffleOk = gAPI.sendCommand(26, (__bridge CFDictionaryRef)shuffleOpts);
    Boolean repeatOk = gAPI.sendCommand(25, (__bridge CFDictionaryRef)repeatOpts);
    BOOL ok = (shuffleOk || repeatOk) ? YES : NO;
    write_json_line(@{
        @"type": @"ack",
        @"op": @"setmode",
        @"mode": mode,
        @"accepted": @YES,
        @"ok": @(ok)
    });
    return ok;
}

static void handle_stdin_line(NSString *rawLine) {
    NSString *line = [rawLine stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (line.length == 0) {
        return;
    }
    if ([line isEqualToString:@"quit"] || [line isEqualToString:@"exit"]) {
        shutdown_cleanly(0);
        return;
    }
    if ([line isEqualToString:@"get"]) {
        emit_snapshot_async(YES, nil);
        return;
    }
    if ([line hasPrefix:@"send "]) {
        NSString *cmd = [line substringFromIndex:5];
        execute_send_command(cmd);
        schedule_coalesced_emit(120, NO);
        return;
    }
    if ([line hasPrefix:@"seek "]) {
        NSString *arg = [line substringFromIndex:5];
        execute_seek_command(arg);
        schedule_coalesced_emit(120, NO);
        return;
    }
    if ([line hasPrefix:@"setmode "]) {
        NSString *mode = [line substringFromIndex:8];
        execute_setmode_command(mode);
        schedule_coalesced_emit(120, NO);
        return;
    }
}

static void install_parent_exit_watchdog(void) {
    pid_t parentPid = getppid();
    if (parentPid <= 1) {
        shutdown_cleanly(0);
        return;
    }
    gParentExitSource = dispatch_source_create(
        DISPATCH_SOURCE_TYPE_PROC,
        (uintptr_t)parentPid,
        DISPATCH_PROC_EXIT,
        dispatch_get_main_queue()
    );
    if (gParentExitSource) {
        dispatch_source_set_event_handler(gParentExitSource, ^{
            shutdown_cleanly(0);
        });
        dispatch_resume(gParentExitSource);
    }
    // Guard against parent exiting between getppid() and dispatch_resume().
    if (getppid() != parentPid) {
        shutdown_cleanly(0);
    }
}

static void install_stdin_command_reader(void) {
    int flags = fcntl(STDIN_FILENO, F_GETFL, 0);
    if (flags >= 0) {
        (void)fcntl(STDIN_FILENO, F_SETFL, flags | O_NONBLOCK);
    }
    NSMutableData *buffer = [NSMutableData data];
    __block BOOL discardingOversizedLine = NO;
    gStdinReadSource = dispatch_source_create(
        DISPATCH_SOURCE_TYPE_READ,
        STDIN_FILENO,
        0,
        dispatch_get_main_queue()
    );
    if (!gStdinReadSource) {
        return;
    }
    dispatch_source_set_event_handler(gStdinReadSource, ^{
        uint8_t chunk[1024];
        for (;;) {
            ssize_t n = read(STDIN_FILENO, chunk, sizeof(chunk));
            if (n > 0) {
                NSUInteger offset = 0;
                NSUInteger total = (NSUInteger)n;
                while (offset < total) {
                    if (discardingOversizedLine) {
                        const uint8_t *nl = memchr(chunk + offset, '\n', total - offset);
                        if (!nl) {
                            break;
                        }
                        discardingOversizedLine = NO;
                        offset = (NSUInteger)(nl - chunk) + 1;
                        continue;
                    }
                    const uint8_t *nl = memchr(chunk + offset, '\n', total - offset);
                    NSUInteger segLen = nl ? (NSUInteger)(nl - (chunk + offset)) : (total - offset);
                    if (buffer.length + segLen > kMaxStdinLineBytes) {
                        [buffer setLength:0];
                        if (nl) {
                            offset = (NSUInteger)(nl - chunk) + 1;
                        } else {
                            discardingOversizedLine = YES;
                            break;
                        }
                        continue;
                    }
                    if (segLen > 0) {
                        [buffer appendBytes:(chunk + offset) length:segLen];
                    }
                    if (nl) {
                        NSString *line = [[NSString alloc] initWithData:buffer encoding:NSUTF8StringEncoding];
                        [buffer setLength:0];
                        if (line) {
                            handle_stdin_line(line);
                        }
                        offset = (NSUInteger)(nl - chunk) + 1;
                    } else {
                        offset = total;
                    }
                }
            } else if (n == 0) {
                // Parent closed stdin pipe -> exit cleanly.
                shutdown_cleanly(0);
                return;
            } else {
                if (errno == EAGAIN || errno == EWOULDBLOCK) {
                    break;
                }
                shutdown_cleanly(0);
                return;
            }
        }
    });
    dispatch_resume(gStdinReadSource);
}

static void run_stream_mode(void) {
    signal(SIGPIPE, SIG_IGN);
    install_parent_exit_watchdog();
    install_stdin_command_reader();

    if (gAPI.registerNotifs) {
        gAPI.registerNotifs(dispatch_get_main_queue());
        gStreamRegistered = YES;
    }

    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    NSArray<NSString *> *names = @[
        gAPI.notifInfoChanged,
        gAPI.notifIsPlayingChanged,
        gAPI.notifAppChanged
    ];
    for (NSString *name in names) {
        [nc addObserverForName:name object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(__unused NSNotification *note) {
            schedule_coalesced_emit(35, NO);
        }];
    }

    // Push immediate initial snapshot once notifications are armed.
    emit_snapshot_async(YES, nil);
    CFRunLoopRun();
    shutdown_cleanly(0);
}

static void run_dispatch(NSString *action, NSString *arg) {
    if (!load_mediaremote_api()) {
        write_json_line(@{ @"type": @"error", @"ok": @NO, @"reason": @"mediaremote_unavailable" });
        shutdown_cleanly(2);
    }

    if ([action isEqualToString:@"stream"]) {
        run_stream_mode();
        return;
    }

    if ([action isEqualToString:@"send"]) {
        BOOL ok = execute_send_command(arg ?: @"toggle");
        shutdown_cleanly(ok ? 0 : 1);
        return;
    }

    if ([action isEqualToString:@"seek"]) {
        BOOL ok = execute_seek_command(arg ?: @"0");
        shutdown_cleanly(ok ? 0 : 1);
        return;
    }

    // Default one-shot `get`: emit snapshot and exit (with 3s safety timeout).
    dispatch_after(
        dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC),
        dispatch_get_main_queue(),
        ^{
            write_json_line(@{ @"type": @"error", @"ok": @NO, @"reason": @"timeout" });
            shutdown_cleanly(3);
        }
    );
    emit_snapshot_async(YES, ^{
        shutdown_cleanly(0);
    });
    CFRunLoopRun();
    shutdown_cleanly(0);
}

// Exported XSUB entrypoint invoked via `/usr/bin/perl` `DynaLoader::dl_install_xsub`.
__attribute__((visibility("default")))
void wp_mr_perl_entry(void *my_perl, void *cv) {
    (void)my_perl;
    (void)cv;
    @autoreleasepool {
        const char *actionC = getenv("WP_MR_ACTION");
        const char *argC = getenv("WP_MR_ARG");
        NSString *action = actionC ? [NSString stringWithUTF8String:actionC] : @"get";
        NSString *arg = argC ? [NSString stringWithUTF8String:argC] : nil;
        run_dispatch(action, arg);
    }
}
