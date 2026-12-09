//
//  SherpaTTSBridge.m
//  微星阅读
//

#import "SherpaTTSBridge.h"

// 链接了 sherpa-onnx 才编译真实实现。
// 头文件查找顺序：
//   1) <sherpa-onnx/c-api/c-api.h>  （HEADER_SEARCH_PATHS 指向 xcframework/Headers）
//   2) "sherpa-onnx/c-api/c-api.h"  （同目录相对路径）
//   3) 若定义了 WEIXING_FORCE_SHERPA（构建脚本注入），则强制启用
#if defined(WEIXING_FORCE_SHERPA)
#define WEIXING_HAS_SHERPA 1
#elif __has_include(<sherpa-onnx/c-api/c-api.h>)
#define WEIXING_HAS_SHERPA 1
#elif __has_include("sherpa-onnx/c-api/c-api.h")
#define WEIXING_HAS_SHERPA 1
#else
#define WEIXING_HAS_SHERPA 0
#endif

#if WEIXING_HAS_SHERPA
#if __has_include(<sherpa-onnx/c-api/c-api.h>)
#import <sherpa-onnx/c-api/c-api.h>
#else
#import "sherpa-onnx/c-api/c-api.h"
#endif
#endif

@implementation WeixingTTSAudio

- (instancetype)initWithSamples:(NSArray<NSNumber *> *)samples
                     sampleRate:(int32_t)sampleRate {
    self = [super init];
    if (self) {
        _samples = samples;
        _sampleRate = sampleRate;
    }
    return self;
}

@end

@implementation WeixingTTS {
#if WEIXING_HAS_SHERPA
    const SherpaOnnxOfflineTts *_tts;
#endif
}

+ (BOOL)isCompiledWithSherpa {
#if WEIXING_HAS_SHERPA
    return YES;
#else
    return NO;
#endif
}

- (nullable instancetype)initWithModelPath:(NSString *)modelPath
                               lexiconPath:(NSString *)lexiconPath
                                tokensPath:(NSString *)tokensPath
                              ruleFstPaths:(NSArray<NSString *> *)ruleFstPaths
                                numThreads:(int32_t)numThreads
                                noiseScale:(float)noiseScale
                               noiseScaleW:(float)noiseScaleW
                              lengthScale:(float)lengthScale {
    self = [super init];
    if (!self) {
        return nil;
    }
#if WEIXING_HAS_SHERPA
    if (modelPath.length == 0 ||
        ![[NSFileManager defaultManager] fileExistsAtPath:modelPath]) {
        return nil;
    }

    SherpaOnnxOfflineTtsConfig config;
    memset(&config, 0, sizeof(config));

    // VITS 模型配置
    config.model.vits.model = modelPath.UTF8String;
    config.model.vits.lexicon = lexiconPath.length > 0 ? lexiconPath.UTF8String : NULL;
    config.model.vits.tokens = tokensPath.length > 0 ? tokensPath.UTF8String : NULL;
    config.model.vits.data_dir = NULL;
    config.model.vits.dict_dir = NULL;
    config.model.vits.noise_scale = noiseScale > 0 ? noiseScale : 0.667f;
    config.model.vits.noise_scale_w = noiseScaleW > 0 ? noiseScaleW : 0.8f;
    config.model.vits.length_scale = lengthScale > 0 ? lengthScale : 1.0f;

    config.model.num_threads = numThreads > 0 ? numThreads : 2;
    config.model.debug = 0;
    config.model.provider = "cpu";

    // 规则 FST（数字/日期/电话的读法）
    NSString *ruleFsts = ruleFstPaths.count > 0
        ? [ruleFstPaths componentsJoinedByString:@","]
        : nil;
    config.rule_fsts = ruleFsts.length > 0 ? ruleFsts.UTF8String : NULL;
    config.rule_fars = NULL;
    config.max_num_sentences = 1;
    config.silence_scale = 0.2f;

    _tts = SherpaOnnxCreateOfflineTts(&config);
    if (_tts == NULL) {
        return nil;
    }
    return self;
#else
    return nil;
#endif
}

- (int32_t)sampleRate {
#if WEIXING_HAS_SHERPA
    if (_tts == NULL) {
        return 0;
    }
    return SherpaOnnxOfflineTtsSampleRate(_tts);
#else
    return 0;
#endif
}

- (nullable WeixingTTSAudio *)generateWithText:(NSString *)text
                                     speakerId:(int32_t)speakerId
                                         speed:(float)speed {
#if WEIXING_HAS_SHERPA
    if (_tts == NULL || text.length == 0) {
        return nil;
    }
    const SherpaOnnxGeneratedAudio *audio =
        SherpaOnnxOfflineTtsGenerate(_tts, text.UTF8String, speakerId, speed);
    if (audio == NULL || audio->samples == NULL || audio->n <= 0) {
        if (audio != NULL) {
            SherpaOnnxDestroyOfflineTtsGeneratedAudio(audio);
        }
        return nil;
    }

    int32_t count = audio->n;
    NSMutableArray<NSNumber *> *samples = [NSMutableArray arrayWithCapacity:(NSUInteger)count];
    for (int32_t i = 0; i < count; i++) {
        [samples addObject:@(audio->samples[i])];
    }
    int32_t rate = audio->sample_rate;
    SherpaOnnxDestroyOfflineTtsGeneratedAudio(audio);

    return [[WeixingTTSAudio alloc] initWithSamples:samples sampleRate:rate];
#else
    return nil;
#endif
}

- (void)destroy {
#if WEIXING_HAS_SHERPA
    if (_tts != NULL) {
        SherpaOnnxDestroyOfflineTts(_tts);
        _tts = NULL;
    }
#endif
}

- (void)dealloc {
    [self destroy];
}

@end