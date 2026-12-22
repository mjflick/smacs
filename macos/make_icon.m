#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import <CoreGraphics/CoreGraphics.h>
#include <stdio.h>
#include <sys/stat.h>

static void render_icon_png(NSString *path, int px) {
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc]
        initWithBitmapDataPlanes:NULL
                      pixelsWide:px
                      pixelsHigh:px
                   bitsPerSample:8
                 samplesPerPixel:4
                        hasAlpha:YES
                        isPlanar:NO
                  colorSpaceName:NSCalibratedRGBColorSpace
                     bytesPerRow:0
                    bitsPerPixel:0];
    [rep setSize:NSMakeSize(px, px)];

    NSGraphicsContext *nsCtx = [NSGraphicsContext graphicsContextWithBitmapImageRep:rep];
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext:nsCtx];

    CGContextRef ctx = [nsCtx CGContext];
    CGContextSetInterpolationQuality(ctx, kCGInterpolationHigh);
    CGContextSetAllowsAntialiasing(ctx, true);
    CGContextSetShouldAntialias(ctx, true);

    CGFloat s = (CGFloat)px / 1024.0;
    CGContextScaleCTM(ctx, s, s);

    // Clear transparent canvas
    CGContextClearRect(ctx, CGRectMake(0, 0, 1024, 1024));

    // Squircle bounds (standard macOS icon inset)
    CGRect box = CGRectMake(100, 100, 824, 824);
    CGFloat radius = 185.0;
    NSBezierPath *squircle = [NSBezierPath bezierPathWithRoundedRect:box xRadius:radius yRadius:radius];

    // Drop shadow
    CGContextSaveGState(ctx);
    NSShadow *shadow = [[NSShadow alloc] init];
    [shadow setShadowOffset:NSMakeSize(0, -18)];
    [shadow setShadowBlurRadius:34];
    [shadow setShadowColor:[NSColor colorWithCalibratedRed:0 green:0 blue:0 alpha:0.45]];
    [shadow set];
    [[NSColor colorWithCalibratedRed:0.06 green:0.09 blue:0.16 alpha:1.0] setFill];
    [squircle fill];
    [shadow release];
    CGContextRestoreGState(ctx);

    // Clip to squircle and draw midnight gradient
    CGContextSaveGState(ctx);
    [squircle addClip];

    NSGradient *bgGrad = [[NSGradient alloc] initWithColorsAndLocations:
        [NSColor colorWithCalibratedRed:0.13 green:0.19 blue:0.30 alpha:1.0], 0.0,
        [NSColor colorWithCalibratedRed:0.07 green:0.11 blue:0.20 alpha:1.0], 0.55,
        [NSColor colorWithCalibratedRed:0.04 green:0.06 blue:0.12 alpha:1.0], 1.0,
        nil];
    [bgGrad drawInBezierPath:squircle angle:270.0];
    [bgGrad release];

    // Subtle radial glow behind cursor
    NSGradient *glow = [[NSGradient alloc] initWithStartingColor:
        [NSColor colorWithCalibratedRed:0.13 green:0.83 blue:0.93 alpha:0.20]
        endingColor:[NSColor colorWithCalibratedRed:0.13 green:0.83 blue:0.93 alpha:0.0]];
    [glow drawInRect:CGRectMake(260, 140, 620, 620) relativeCenterPosition:NSZeroPoint];
    [glow release];

    // Translucent syntax-colored code line bars on the right
    struct { CGFloat y; CGFloat w; CGFloat r; CGFloat g; CGFloat b; CGFloat a; } bars[] = {
        { 670, 250, 0.20, 0.83, 0.60, 0.72 }, // emerald
        { 570, 310, 0.22, 0.74, 0.97, 0.65 }, // sky
        { 470, 210, 0.65, 0.55, 0.98, 0.68 }, // violet
        { 370, 275, 0.98, 0.75, 0.14, 0.68 }, // amber
        { 270, 180, 0.58, 0.64, 0.72, 0.42 }, // muted slate
    };
    for (int i = 0; i < 5; i++) {
        NSBezierPath *bar = [NSBezierPath bezierPathWithRoundedRect:
            CGRectMake(535, bars[i].y, bars[i].w, 42) xRadius:21 yRadius:21];
        [[NSColor colorWithCalibratedRed:bars[i].r green:bars[i].g blue:bars[i].b alpha:bars[i].a] setFill];
        [bar fill];
    }

    // Subtle vertical divider / gutter line
    NSBezierPath *gutter = [NSBezierPath bezierPathWithRoundedRect:
        CGRectMake(492, 235, 6, 535) xRadius:3 yRadius:3];
    [[NSColor colorWithCalibratedRed:1.0 green:1.0 blue:1.0 alpha:0.12] setFill];
    [gutter fill];

    // Crisp "S" monogram on left-center
    NSFont *font = [NSFont systemFontOfSize:470 weight:NSFontWeightBold];
    NSDictionary *attrs = @{
        NSFontAttributeName: font,
        NSForegroundColorAttributeName: [NSColor colorWithCalibratedRed:0.95 green:0.97 blue:1.0 alpha:0.98]
    };
    NSAttributedString *astr = [[NSAttributedString alloc] initWithString:@"S" attributes:attrs];
    NSSize tsz = [astr size];
    [astr drawAtPoint:NSMakePoint(188, 512 - tsz.height * 0.52)];
    [astr release];

    // Glowing cyan editor cursor bar beside the S
    CGContextSaveGState(ctx);
    NSShadow *curGlow = [[NSShadow alloc] init];
    [curGlow setShadowOffset:NSZeroSize];
    [curGlow setShadowBlurRadius:24];
    [curGlow setShadowColor:[NSColor colorWithCalibratedRed:0.13 green:0.83 blue:0.93 alpha:0.85]];
    [curGlow set];
    NSBezierPath *cursor = [NSBezierPath bezierPathWithRoundedRect:
        CGRectMake(442, 252, 26, 505) xRadius:13 yRadius:13];
    [[NSColor colorWithCalibratedRed:0.13 green:0.83 blue:0.93 alpha:1.0] setFill];
    [cursor fill];
    [curGlow release];
    CGContextRestoreGState(ctx);

    // Subtle inner rim highlight
    [[NSColor colorWithCalibratedRed:1.0 green:1.0 blue:1.0 alpha:0.18] setStroke];
    [squircle setLineWidth:8.0];
    [squircle stroke];

    CGContextRestoreGState(ctx);
    [NSGraphicsContext restoreGraphicsState];

    NSData *png = [rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
    [png writeToFile:path atomically:YES];
    [rep release];
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        const char *outDir = (argc > 1) ? argv[1] : "Smacs.iconset";
        NSString *dir = [NSString stringWithUTF8String:outDir];
        [[NSFileManager defaultManager] createDirectoryAtPath:dir
                                  withIntermediateDirectories:YES
                                                   attributes:nil
                                                        error:nil];

        struct { const char *name; int px; } entries[] = {
            { "icon_16x16.png", 16 },
            { "icon_16x16@2x.png", 32 },
            { "icon_32x32.png", 32 },
            { "icon_32x32@2x.png", 64 },
            { "icon_128x128.png", 128 },
            { "icon_128x128@2x.png", 256 },
            { "icon_256x256.png", 256 },
            { "icon_256x256@2x.png", 512 },
            { "icon_512x512.png", 512 },
            { "icon_512x512@2x.png", 1024 },
        };

        for (int i = 0; i < 10; i++) {
            NSString *p = [dir stringByAppendingPathComponent:[NSString stringWithUTF8String:entries[i].name]];
            render_icon_png(p, entries[i].px);
        }
    }
    return 0;
}
