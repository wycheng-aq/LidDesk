#import "Bridge.h"
#import "Device.h"
#include <fcntl.h>
#include <libproc.h>
#include <sys/file.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/un.h>
#include <unistd.h>

static dispatch_source_t acceptSource;
static int lifetime = -1;
static NSString *endpoint(void) {
#ifdef LD_TEST
    NSString *name = LDDataFolder().stringByDeletingLastPathComponent;
    return [name stringByAppendingPathComponent:@"lab.sock"];
#else
    char folder[PATH_MAX] = {0};
    if (!confstr(_CS_DARWIN_USER_TEMP_DIR, folder, sizeof(folder)))
        return nil;
    NSString *bundle = NSBundle.mainBundle.bundleIdentifier;
    if (!bundle.length)
        return nil;
    return [@(folder)
        stringByAppendingPathComponent:[NSString stringWithFormat:@"ld-%08x.sock", (unsigned)bundle.hash]];
#endif
}
static BOOL address(struct sockaddr_un *addr) {
    NSString *path = endpoint();
    if (!path.length || ![path getFileSystemRepresentation:addr->sun_path maxLength:sizeof(addr->sun_path)])
        return NO;
    addr->sun_family = AF_UNIX;
    addr->sun_len = sizeof(*addr);
    return YES;
}
static BOOL peerOK(int fd) {
    uid_t uid;
    gid_t gid;
    pid_t pid;
    socklen_t n = sizeof(pid);
    char selfPath[PROC_PIDPATHINFO_MAXSIZE] = {0}, otherPath[PROC_PIDPATHINFO_MAXSIZE] = {0};
    return getpeereid(fd, &uid, &gid) == 0 && uid == geteuid() &&
           getsockopt(fd, SOL_LOCAL, LOCAL_PEERPID, &pid, &n) == 0 && pid > 1 &&
           proc_pidpath(getpid(), selfPath, sizeof(selfPath)) > 0 &&
           proc_pidpath(pid, otherPath, sizeof(otherPath)) > 0 && !strcmp(selfPath, otherPath);
}
static void configure(int fd) {
    struct timeval timeout = {3, 0};
    int one = 1;
    setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, sizeof(timeout));
    setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &timeout, sizeof(timeout));
    setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, sizeof(one));
    fcntl(fd, F_SETFD, FD_CLOEXEC);
}
static BOOL transfer(int fd, void *p, size_t length, BOOL writing) {
    size_t pos = 0;
    while (pos < length) {
        ssize_t n =
            writing ? write(fd, (char *)p + pos, length - pos) : read(fd, (char *)p + pos, length - pos);
        if (n < 0 && errno == EINTR)
            continue;
        if (n <= 0)
            return NO;
        pos += n;
    }
    return YES;
}
static BOOL sendJSON(int fd, NSDictionary *message) {
    NSData *bytes = LDJSON(message);
    if (!bytes.length || bytes.length > 131072)
        return NO;
    uint32_t size = (uint32_t)bytes.length;
    return transfer(fd, &size, sizeof(size), YES) && transfer(fd, (void *)bytes.bytes, size, YES);
}
static NSDictionary *readJSON(int fd, uint32_t limit) {
    uint32_t n;
    if (!transfer(fd, &n, sizeof(n), NO) || !n || n > limit)
        return nil;
    NSMutableData *data = [NSMutableData dataWithLength:n];
    if (!transfer(fd, data.mutableBytes, n, NO))
        return nil;
    id value = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    return [value isKindOfClass:NSDictionary.class] ? value : nil;
}
BOOL LDServe(LDBridgeHandler handler) {
    struct sockaddr_un addr = {0};
    if (lifetime >= 0 || !address(&addr))
        return NO;
    NSString *file = [endpoint() stringByAppendingString:@".lock"];
    lifetime = open(file.fileSystemRepresentation, O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW, 0600);
    if (lifetime < 0)
        return NO;
    if (flock(lifetime, LOCK_EX | LOCK_NB)) {
        close(lifetime);
        lifetime = -1;
        return NO;
    }
    int sock = socket(AF_UNIX, SOCK_STREAM, 0);
    unlink(addr.sun_path);
    if (sock < 0 || bind(sock, (struct sockaddr *)&addr, sizeof(addr)) || chmod(addr.sun_path, 0600) ||
        listen(sock, 16) || fcntl(sock, F_SETFL, O_NONBLOCK)) {
        if (sock >= 0)
            close(sock);
        LDShutdownBridge();
        return NO;
    }
    fcntl(sock, F_SETFD, FD_CLOEXEC);
    dispatch_queue_t queue = dispatch_queue_create("LidDesk.command", DISPATCH_QUEUE_SERIAL);
    acceptSource = dispatch_source_create(DISPATCH_SOURCE_TYPE_READ, sock, 0, queue);
    dispatch_source_set_event_handler(acceptSource, ^{
        @autoreleasepool {
            int fd = accept(sock, NULL, NULL);
            if (fd < 0)
                return;
            configure(fd);
            fcntl(fd, F_SETFL, 0);
            if (peerOK(fd)) {
                NSDictionary *request = readJSON(fd, 8192);
                if (request && [request[@"op"] isKindOfClass:NSString.class]) {
                    double received = LDTime();
                    __block NSDictionary *response;
                    dispatch_sync(dispatch_get_main_queue(), ^{
                        if (LDTime() - received < 2.5)
                            response = handler(request);
                    });
                    sendJSON(fd, response ?: @{@"ok" : @NO, @"error" : @"host-timeout"});
                }
            }
            close(fd);
        }
    });
    dispatch_source_set_cancel_handler(acceptSource, ^{
        close(sock);
    });
    dispatch_resume(acceptSource);
    return YES;
}
void LDShutdownBridge(void) {
    if (acceptSource) {
        dispatch_source_cancel(acceptSource);
        acceptSource = nil;
    }
    if (lifetime >= 0) {
        unlink(endpoint().fileSystemRepresentation);
        close(lifetime);
        lifetime = -1;
    }
}
int LDCallBridge(void) {
    NSMutableData *data = [NSMutableData data];
    uint8_t buf[2048];
    ssize_t n;
    while (data.length <= 8192 && (n = read(STDIN_FILENO, buf, sizeof(buf))) > 0)
        [data appendBytes:buf length:n];
    if (!data.length || data.length > 8192)
        return 2;
    id r = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    if (![r isKindOfClass:NSDictionary.class] || ![r[@"op"] isKindOfClass:NSString.class])
        return 2;
    struct sockaddr_un addr = {0};
    if (!address(&addr))
        return 2;
    int fd = socket(AF_UNIX, SOCK_STREAM, 0);
    if (fd < 0)
        return 1;
    configure(fd);
    NSDictionary *reply = nil;
    if (connect(fd, (struct sockaddr *)&addr, sizeof(addr))) {
        if (errno == ECONNREFUSED || errno == ENOENT)
            reply = @{@"ok" : @NO, @"error" : @"offline"};
    } else if (peerOK(fd) && sendJSON(fd, r))
        reply = readJSON(fd, 131072);
    close(fd);
    NSData *output = LDJSON(reply ?: @{@"ok" : @NO, @"error" : @"bridge-unavailable"});
    fwrite(output.bytes, 1, output.length, stdout);
    putchar('\n');
    return [reply[@"ok"] boolValue] ? 0 : 1;
}
