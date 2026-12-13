#import <Foundation/Foundation.h>
NS_ASSUME_NONNULL_BEGIN

@interface Track : NSObject
@property (copy) NSString *key;
@property (copy) NSString *name;
@property (copy) NSString *status;
@property (copy) NSString *path;
@property BOOL playing, failed;
@property NSInteger effective;
@end

@interface Device : NSObject
@property (copy) NSString *name;
@property unsigned int identifier;
@property NSInteger volume; // -1 when unsupported
@property NSInteger muted;
@end

@interface Mixer : NSObject
@property (readonly, copy) NSArray<Track *> *tracks;
@property (readonly, strong) Device *output;
@property (readonly, strong) Device *input;
@property (readonly) BOOL calling;
- (void)refresh:(NSDictionary<NSString *, NSNumber *> *)levels
          boost:(NSString *)boost enabled:(BOOL)enabled;
- (BOOL)setDevice:(unsigned int)identifier input:(BOOL)input volume:(NSInteger)volume mute:(NSInteger)mute;
- (void)stop;
@end
NS_ASSUME_NONNULL_END
