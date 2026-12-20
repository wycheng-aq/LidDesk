#import "Tasks.h"

static BOOL keyOK(id value) {
    if (![value isKindOfClass:NSString.class] || [value length] != 32)
        return NO;
    return [value rangeOfCharacterFromSet:[NSCharacterSet
                                              characterSetWithCharactersInString:@"0123456789abcdef"]
                                              .invertedSet]
               .location == NSNotFound;
}
static BOOL active(NSString *state) {
    return [@[ @"working", @"waiting", @"unknown" ] containsObject:state];
}
@implementation LDTasks {
    NSMutableDictionary *leases;
    NSMutableDictionary *agents;
    NSInteger serial;
    double clock;
}
- (instancetype)init {
    if ((self = [super init])) {
        leases = [NSMutableDictionary dictionary];
        agents = [NSMutableDictionary dictionary];
    }
    return self;
}
- (NSInteger)leaseCount {
    return leases.count;
}
- (NSInteger)agentCount {
    NSInteger count = 0;
    for (NSDictionary *task in agents.allValues)
        if (active(task[@"state"]))
            count++;
    return count;
}
- (NSInteger)activeCount {
    return self.agentCount + self.leaseCount;
}
- (BOOL)hasFreshWork {
    for (NSDictionary *t in agents.allValues)
        if ([t[@"state"] isEqual:@"working"] || [t[@"state"] isEqual:@"waiting"])
            return YES;
    return NO;
}
- (NSArray *)publicRows {
    NSMutableArray *rows = [NSMutableArray array];
    for (NSDictionary *group in @[ leases, agents ]) {
        for (NSDictionary *t in group.allValues) {
            [rows addObject:@{
                @"source" : t[@"source"],
                @"number" : t[@"number"],
                @"state" : t[@"state"],
                @"children" : @([t[@"children"] count]),
                @"age" : @(MAX(0, (int)(clock - [t[@"changed"] doubleValue])))
            }];
        }
    }
    return [rows sortedArrayUsingDescriptors:@[ [NSSortDescriptor sortDescriptorWithKey:@"number"
                                                                              ascending:YES] ]];
}
- (NSString *)acquire:(NSString *)kind seconds:(NSInteger)limit now:(double)now {
    if (![@[ @"run", @"mcp", @"cli", @"watch" ] containsObject:kind] || limit < 1 || limit > 14400 ||
        leases.count >= 32)
        return nil;
    clock = now;
    NSString *token = NSUUID.UUID.UUIDString;
    double end = now + limit;
    // A vanished MCP server or command wrapper cannot leave a 4-hour hold.
    leases[token] = [@{
        @"source" : kind,
        @"number" : @(++serial),
        @"state" : @"working",
        @"changed" : @(now),
        @"until" : @(end),
        @"due" : @([kind isEqual:@"cli"] ? end : MIN(end, now + 45))
    } mutableCopy];
    _lastTransition = @"working";
    return token;
}
- (BOOL)hasLease:(NSString *)identifier {
    return [identifier isKindOfClass:NSString.class] && leases[identifier] != nil;
}
- (BOOL)renew:(NSString *)identifier now:(double)now {
    if (![self hasLease:identifier])
        return NO;
    NSMutableDictionary *t = leases[identifier];
    if (now >= [t[@"due"] doubleValue])
        return NO;
    if (![t[@"source"] isEqual:@"cli"])
        t[@"due"] = @(MIN([t[@"until"] doubleValue], now + 45));
    return YES;
}
- (BOOL)releaseLease:(NSString *)identifier {
    if (![self hasLease:identifier])
        return NO;
    [leases removeObjectForKey:identifier];
    _lastTransition = @"done";
    return YES;
}
- (BOOL)observe:(NSDictionary *)event now:(double)now {
    NSString *kind = event[@"source"], *session = event[@"session"], *turn = event[@"turn"],
             *child = event[@"child"], *action = event[@"event"];
    if (![@[ @"codex", @"claude" ] containsObject:kind] || !keyOK(session) || (turn && !keyOK(turn)) ||
        (child && !keyOK(child)) ||
        ![@[ @"start", @"busy", @"wait", @"done", @"failed", @"cancel", @"end", @"childStart", @"childEnd" ]
            containsObject:action])
        return NO;
    BOOL childEvent = [action hasPrefix:@"child"];
    if (childEvent && !child)
        return NO;
    NSString *key = [NSString stringWithFormat:@"%@/%@", kind, session];
    clock = now;
    _lastTransition = nil;
    NSMutableDictionary *t = agents[key];
    BOOL start = [action isEqual:@"start"];
    if (!t) {
        if (child && !childEvent)
            return NO;
        if (!start && ![action isEqual:@"busy"] && ![action isEqual:@"childStart"])
            return NO;
        if (agents.count >= 64)
            return NO;
        t = [@{
            @"source" : kind,
            @"number" : @(++serial),
            @"children" : [NSMutableSet set],
            @"retired" : [NSMutableArray array],
            @"state" : @"new",
            @"turn" : turn ?: @"",
            @"root" : @"working",
            @"started" : @(now)
        } mutableCopy];
        agents[key] = t;
    }
    NSMutableSet *children = t[@"children"];
    NSMutableArray *retired = t[@"retired"];
    NSString *old = t[@"state"];
    // A child can outlive the turn that launched it. Late child exits must
    // still retire that child, but never retire or replace the current turn.
    if (turn && [retired containsObject:turn] && ![action isEqual:@"childEnd"])
        return NO;
    if (child && !childEvent && (start || ![children containsObject:child]))
        return NO;
    if (start) {
        if (turn && [t[@"turn"] isEqual:turn] && !active(old) && ![old isEqual:@"new"])
            return NO;
        if (turn && ![turn isEqual:t[@"turn"]] && [t[@"turn"] length]) {
            [retired addObject:t[@"turn"]];
            if (retired.count > 32)
                [retired removeObjectAtIndex:0];
        }
        t[@"turn"] = turn ?: @"";
        if (!active(old))
            t[@"started"] = @(now);
        t[@"root"] = @"working";
    } else if (childEvent) {
        if ([action isEqual:@"childStart"]) {
            if (turn && [t[@"turn"] length] && ![t[@"turn"] isEqual:turn])
                return NO;
            if (children.count >= 128 || (!active(old) && ![old isEqual:@"new"]))
                return NO;
            [children addObject:child];
        } else {
            if (![children containsObject:child])
                return NO;
            [children removeObject:child];
        }
    } else {
        if (turn && [t[@"turn"] length] && ![t[@"turn"] isEqual:turn] && !child)
            return NO;
        if (!active(old) && ![old isEqual:@"new"])
            return NO;
        if (child) {
            // Child tool events must not finish, pause or replace their parent.
            if (![children containsObject:child])
                return NO;
        } else {
            t[@"root"] = @{
                @"wait" : @"waiting",
                @"done" : @"done",
                @"failed" : @"failed",
                @"cancel" : @"interrupted",
                @"end" : @"interrupted",
                @"busy" : @"working"
            }[action];
            if ([action isEqual:@"end"])
                [children removeAllObjects];
        }
    }
    NSString *next = children.count ? @"working" : t[@"root"];
    t[@"seen"] = @(now);
    if (![old isEqual:next]) {
        t[@"state"] = next;
        t[@"changed"] = @(now);
        _lastTransition = next;
    }
    return YES;
}
- (void)advance:(double)now {
    clock = now;
    _lastTransition = nil;
    for (NSString *k in leases.allKeys) {
        if (now >= [leases[k][@"due"] doubleValue]) {
            [leases removeObjectForKey:k];
            _lastTransition = @"expired";
        }
    }
    for (NSString *k in agents.allKeys) {
        NSMutableDictionary *t = agents[k];
        NSString *state = t[@"state"];
        double age = now - [t[@"changed"] doubleValue];
        if (!active(state)) {
            if (age >= 600)
                [agents removeObjectForKey:k];
            continue;
        }
        NSString *next = nil;
        if (now - [t[@"started"] doubleValue] >= 14400)
            next = @"expired";
        else if ([state isEqual:@"waiting"] && age >= 900)
            next = @"waitLimit";
        else if ([state isEqual:@"working"] && now - [t[@"seen"] doubleValue] >= 1800)
            next = @"unknown";
        else if ([state isEqual:@"unknown"] && age >= 300)
            next = @"lost";
        if (next) {
            t[@"state"] = next;
            t[@"changed"] = @(now);
            _lastTransition = next;
            if (!active(next))
                [t[@"children"] removeAllObjects];
        }
    }
}
- (void)cancelLeases {
    [leases removeAllObjects];
}
- (void)cancelAll {
    [self cancelLeases];
    [self clearAgents];
}
- (void)clearAgents {
    [agents removeAllObjects];
    _lastTransition = nil;
}
@end
