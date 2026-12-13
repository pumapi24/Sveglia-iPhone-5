#import "SVHubClient.h"
#import "SVSettings.h"
#import "SVHubURL.h"

@interface SVHubClient () <NSURLSessionTaskDelegate>
@end

static NSString *SVBearer(NSString *token);   // unico punto dove si scrive "Bearer " (dopo la whitelist)

@implementation SVHubClient {
    NSURLSession *_session;
}

+ (instancetype)shared {
    static SVHubClient *c;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ c = [[SVHubClient alloc] init]; });
    return c;
}

- (instancetype)init {
    if ((self = [super init])) {
        NSURLSessionConfiguration *cfg = [NSURLSessionConfiguration ephemeralSessionConfiguration];
        cfg.timeoutIntervalForRequest = SV_TIMEOUT_SECONDS;
        cfg.timeoutIntervalForResource = SV_TIMEOUT_SECONDS + 2;
        cfg.requestCachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
        cfg.URLCache = nil;
        cfg.HTTPCookieStorage = nil;
        cfg.HTTPMaximumConnectionsPerHost = 2;
        cfg.allowsCellularAccess = NO;        // solo Wi-Fi dell'hotspot
        _session = [NSURLSession sessionWithConfiguration:cfg delegate:self delegateQueue:nil];
    }
    return self;
}

- (void)call:(NSString *)method path:(NSString *)path token:(NSString *)token
         hub:(NSString *)hub done:(SVHubDone)done
{
    if (!token) token = [SVSettings token];
    if (!hub) hub = [SVSettings hubURL];
    // difesa in profondita': anche un valore vecchio salvato deve stare nella whitelist,
    // altrimenti nessuna richiesta (e quindi il token non parte mai verso altri indirizzi)
    NSURL *url = [SVHubURL requestURLForHub:hub path:path];
    if (!url) {
        dispatch_async(dispatch_get_main_queue(), ^{ done([SVHubResult resultHubNotAllowed]); });
        return;
    }
    if (![token length]) {
        dispatch_async(dispatch_get_main_queue(), ^{ done([SVHubResult resultMissingToken]); });
        return;
    }
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url
                                                       cachePolicy:NSURLRequestReloadIgnoringLocalCacheData
                                                   timeoutInterval:SV_TIMEOUT_SECONDS];
    req.HTTPMethod = method;
    [req setValue:SVBearer(token) forHTTPHeaderField:@"Authorization"];
    [req setValue:@"application/json" forHTTPHeaderField:@"Accept"];
    if ([method isEqualToString:@"POST"]) {
        req.HTTPBody = [NSData data];                    // Content-Length: 0
        [req setValue:@"0" forHTTPHeaderField:@"Content-Length"];
    }
    NSURLSessionDataTask *t = [_session dataTaskWithRequest:req
        completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
            NSInteger status = 0, netErr = 0;
            if ([resp isKindOfClass:[NSHTTPURLResponse class]]) status = [(NSHTTPURLResponse *)resp statusCode];
            if (err && status == 0) netErr = [err.domain isEqualToString:NSURLErrorDomain] ? err.code : -1;
            SVHubResult *r = [SVHubResult resultForPath:path status:status body:data netError:netErr];
            dispatch_async(dispatch_get_main_queue(), ^{ done(r); });
        }];
    [t resume];
}
- (NSURL *)urlForPath:(NSString *)path {
    if (![SVSettings token]) return nil;
    return [SVHubURL requestURLForHub:[SVSettings hubURL] path:path];
}

- (NSDictionary *)authHeaders {
    NSString *t = [SVSettings token];
    return t ? @{@"Authorization": SVBearer(t)} : @{};
}

- (void)send:(NSString *)method path:(NSString *)path json:(id)json
     timeout:(NSTimeInterval)timeout done:(void (^)(NSInteger, id, NSData *))done
{
    NSURL *url = [self urlForPath:path];
    if (!url) { if (done) dispatch_async(dispatch_get_main_queue(), ^{ done(-1, nil, nil); }); return; }
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url
                                                       cachePolicy:NSURLRequestReloadIgnoringLocalCacheData
                                                   timeoutInterval:timeout];
    req.HTTPMethod = method;
    [req setValue:SVBearer([SVSettings token]) forHTTPHeaderField:@"Authorization"];
    if ([method isEqualToString:@"POST"]) {
        NSData *b = json ? [NSJSONSerialization dataWithJSONObject:json options:0 error:nil] : [NSData data];
        req.HTTPBody = b ?: [NSData data];
        [req setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
        [req setValue:[NSString stringWithFormat:@"%lu", (unsigned long)[req.HTTPBody length]] forHTTPHeaderField:@"Content-Length"];
    }
    NSURLSessionDataTask *t = [_session dataTaskWithRequest:req
        completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
            NSInteger status = [resp isKindOfClass:[NSHTTPURLResponse class]] ? [(NSHTTPURLResponse *)resp statusCode] : 0;
            id obj = nil;
            NSString *ct = [resp isKindOfClass:[NSHTTPURLResponse class]] ? [[(NSHTTPURLResponse *)resp allHeaderFields] objectForKey:@"Content-Type"] : nil;
            if (data.length && [ct hasPrefix:@"application/json"]) obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
            if (done) dispatch_async(dispatch_get_main_queue(), ^{ done(status, obj, data); });
        }];
    [t resume];
}

// Nessun redirect: il hub non ne manda, e cosi' il token non puo' finire su un altro indirizzo.
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task
willPerformHTTPRedirection:(NSHTTPURLResponse *)response newRequest:(NSURLRequest *)request
 completionHandler:(void (^)(NSURLRequest *))completionHandler {
    completionHandler(nil);
}
@end

static NSString *SVBearer(NSString *token) { return [@"Bearer " stringByAppendingString:token]; }
