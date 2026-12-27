/* Draws with the built-in Intel graphics on Intel Macs.
 *
 * On a MacBook Pro with an AMD Radeon Pro 5500M, the window drawn on the AMD card has no text:
 * shapes and timeline show, every label is missing. The same window on the Intel UHD 630 is right.
 * The cause inside Blood's Metal renderer is not known yet.
 *
 * This takes the name the renderer calls to choose a graphics card and picks the low-power one.
 * A Mac with only one card gets that card, and Apple Silicon is not affected.
 * Delete this file once Blood draws text correctly on the AMD card.
 */
#if defined(__x86_64__)
#import <Metal/Metal.h>

id<MTLDevice> MTLCreateSystemDefaultDevice(void) {
    NSArray<id<MTLDevice>> *all = MTLCopyAllDevices();
    id<MTLDevice> chosen = all.firstObject;
    for (id<MTLDevice> device in all) {
        if (device.isLowPower) {
            chosen = device;
            break;
        }
    }
#if !__has_feature(objc_arc)
    /* The caller owns the result, as with the system function. */
    [chosen retain];
    [all release];
#endif
    return chosen;
}
#endif
