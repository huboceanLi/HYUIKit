#import <TargetConditionals.h>

#if TARGET_OS_MACCATALYST && !__has_include(<OpenGLES/EAGLDrawable.h>)
#import <Foundation/Foundation.h>

// HYAsyncDisplayKit 0.3.9 仅用 [CAEAGLLayer class] 判断图层类型。
// Catalyst SDK 缺少相应声明时通过运行时查询，类不存在时返回 Nil。
#define CAEAGLLayer NSClassFromString(@"CAEAGLLayer")
#endif
