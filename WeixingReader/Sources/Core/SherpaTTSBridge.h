//
//  SherpaTTSBridge.h
//  微星阅读
//
//  sherpa-onnx 离线 TTS 的 Objective-C 桥接层。
//  Swift 无法直接实例化 C 结构体（SherpaOnnxOfflineTtsConfig 等），
//  这里用 ObjC 封装成简单接口。
//
//  ⚠️ 仅在项目链接了 sherpa-onnx / onnxruntime 静态库时可用。
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// 合成后的音频数据
@interface WeixingTTSAudio : NSObject
/// 采样点（范围 -1 ~ 1）
@property (nonatomic, strong, readonly) NSArray<NSNumber *> *samples;
/// 采样率
@property (nonatomic, assign, readonly) int32_t sampleRate;
- (instancetype)initWithSamples:(NSArray<NSNumber *> *)samples
                     sampleRate:(int32_t)sampleRate;
@end

/// sherpa-onnx 离线 TTS 封装
@interface WeixingTTS : NSObject

/// 是否编译时链接了 sherpa-onnx 静态库
+ (BOOL)isCompiledWithSherpa;

/// 用 VITS 模型创建 TTS 实例；路径无效时返回 nil
- (nullable instancetype)initWithModelPath:(NSString *)modelPath
                                   lexiconPath:(NSString *)lexiconPath
                                    tokensPath:(NSString *)tokensPath
                                ruleFstPaths:(NSArray<NSString *> *)ruleFstPaths
                                  numThreads:(int32_t)numThreads
                                 noiseScale:(float)noiseScale
                                noiseScaleW:(float)noiseScaleW
                               lengthScale:(float)lengthScale;

/// 当前模型的采样率
- (int32_t)sampleRate;

/// 合成语音；失败返回 nil
- (nullable WeixingTTSAudio *)generateWithText:(NSString *)text
                                      speakerId:(int32_t)speakerId
                                          speed:(float)speed;

/// 释放原生资源
- (void)destroy;

@end

NS_ASSUME_NONNULL_END