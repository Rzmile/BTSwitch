#import <AppKit/AppKit.h>
// 构建时直接绘制图标，生成 iconutil 所需的标准和 Retina 尺寸。
int main(void){@autoreleasepool{
 for(int n=16;n<=512;n*=2){
 if(n==64)continue;
 for(int s=1;s<=2;s++){
 int p=n*s;
 NSBitmapImageRep *img=[[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:p pixelsHigh:p bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
 NSGraphicsContext.currentContext=[NSGraphicsContext graphicsContextWithBitmapImageRep:img];
 NSAffineTransform *t=[NSAffineTransform transform];[t scaleBy:p/1024.];[t concat];
 NSBezierPath *square=[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(74,74,876,876) xRadius:205 yRadius:205];
 NSGradient *g=[[NSGradient alloc]initWithStartingColor:[NSColor colorWithSRGBRed:.16 green:.75 blue:.99 alpha:1] endingColor:[NSColor colorWithSRGBRed:.14 green:.21 blue:.81 alpha:1]];
 [g drawInBezierPath:square angle:-65];
 [NSColor.whiteColor set];
 NSBezierPath *k=[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(208,425,608,355) xRadius:60 yRadius:60]; k.lineWidth=44;[k stroke];
 for(int j=0;j<2;j++)for(int i=0;i<6;i++)[[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(270+i*86,655-82*j,54,47) xRadius:10 yRadius:10] fill];
 [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(360,491,304,41) xRadius:15 yRadius:15]fill];
 NSBezierPath *a=[NSBezierPath bezierPath];a.lineWidth=45;a.lineCapStyle=NSLineCapStyleRound;a.lineJoinStyle=NSLineJoinStyleRound;
 [a moveToPoint:NSMakePoint(295,290)];[a lineToPoint:NSMakePoint(729,290)];
 for(int i=-1;i<=1;i+=2){[a moveToPoint:NSMakePoint(512+142*i,364)];[a lineToPoint:NSMakePoint(512+217*i,290)];[a lineToPoint:NSMakePoint(512+142*i,216)];}
 [a stroke];
 NSString *path=[NSString stringWithFormat:@"Key.iconset/icon_%dx%d%@.png",n,n,s==2?@"@2x":@""];
 [[img representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:path atomically:YES];
 }
 }
}}
