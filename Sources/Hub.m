#import "Hub.h"

static NSArray *modes(void) { return @[ @"desktop", @"background", @"open" ]; }
static NSString *phrase(NSString *key) {
    NSDictionary *terms = @{
        @"armed" : LDT(@"内屏会话就绪"),
        @"closing" : LDT(@"正在检查合盖状态"),
        @"closed" : LDT(@"已合盖"),
        @"restoring" : LDT(@"正在恢复"),
        @"waiting" : LDT(@"等待输入"),
        @"refused" : LDT(@"启动被拒绝"),
        @"ended" : LDT(@"会话结束"),
        @"starting" : LDT(@"开启中"),
        @"stopping" : LDT(@"已请求停止"),
        @"verified" : LDT(@"已接受输入"),
        @"working" : LDT(@"工作中"),
        @"done" : LDT(@"已完成"),
        @"failed" : LDT(@"任务异常"),
        @"interrupted" : LDT(@"已中断"),
        @"unknown" : LDT(@"未知"),
        @"lost" : LDT(@"任务信号中断"),
        @"expired" : LDT(@"任务过期"),
        @"waitLimit" : LDT(@"任务等待超时"),
        @"release" : LDT(@"请求已释放"),
        @"trigger" : LDT(@"规则已触发"),
        @"manualStop" : LDT(@"已手动停止"),
        @"manual" : LDT(@"手动控制"),
        @"tasks" : LDT(@"任务控制"),
        @"rules" : LDT(@"条件控制"),
        @"system" : LDT(@"系统"),
        @"codex" : @"Codex",
        @"claude" : @"Claude Code",
        @"run" : @"Run",
        @"watch" : @"Watch",
        @"mcp" : @"MCP",
        @"cli" : @"CLI",
        @"unplugged" : LDT(@"已拔电"),
        @"budget" : LDT(@"本次电量预算已用完"),
        @"idle" : LDT(@"键鼠空闲超时"),
        @"thermal" : LDT(@"热压力保护"),
        @"temperature" : LDT(@"温度保护"),
        @"battery" : LDT(@"电量保护"),
        @"display" : LDT(@"显示器变化"),
        @"gap" : LDT(@"监控中断"),
        @"timeout" : LDT(@"超时"),
        @"lid" : LDT(@"仅开盖模式已结束"),
        @"lock" : LDT(@"锁屏未确认"),
        @"recovery" : LDT(@"已尝试异常恢复"),
        @"reopened" : LDT(@"已开盖"),
        @"locked" : LDT(@"锁屏暂停"),
        @"timer" : LDT(@"计时结束"),
        @"lidClosed" : LDT(@"请先开盖"),
        @"lidUnknown" : LDT(@"无法读取盖子状态"),
        @"unsupportedOS" : LDT(@"当前实验仅支持 macOS 26 或 27"),
        @"unavailable" : LDT(@"会话已锁定或不可用"),
        @"systemSleep" : LDT(@"系统睡眠已被禁用或状态未知"),
        @"brightness" : LDT(@"请先调亮内屏，或检查亮度读取"),
        @"interfaces" : LDT(@"亮度或锁屏接口不可用"),
        @"limit" : LDT(@"超过会话上限"),
        @"other" : LDT(@"未知"),
        @"none" : @""
    };
    return terms[key] ?: @"—";
}
static NSView *box(NSView *parent, CGFloat y, CGFloat height) {
    NSBox *b = [NSBox new];
    b.boxType = NSBoxCustom;
    b.cornerRadius = 14;
    b.fillColor = NSColor.controlBackgroundColor;
    b.borderColor = NSColor.separatorColor;
    b.borderWidth = 1;
    b.contentViewMargins = NSZeroSize;
    b.frame = NSMakeRect(0, y, 616, height);
    [parent addSubview:b];
    return b.contentView;
}
static NSTextField *note(NSView *v, NSString *text, CGFloat x, CGFloat y, CGFloat w, CGFloat h) {
    NSTextField *f = [NSTextField wrappingLabelWithString:text];
    f.frame = NSMakeRect(x, y, w, h);
    f.textColor = NSColor.secondaryLabelColor;
    f.font = [NSFont systemFontOfSize:12.5];
    [v addSubview:f];
    return f;
}
static void title(NSView *v, NSString *text, CGFloat y) {
    LDLabel(v, text, NSMakeRect(17, y, 550, 24), 16, NSFontWeightSemibold);
}
static NSTextView *scrollText(NSView *v, NSRect frame) {
    NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:frame];
    scroll.hasVerticalScroller = YES;
    scroll.drawsBackground = NO;
    scroll.borderType = NSNoBorder;
    NSTextView *text =
        [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, frame.size.width, frame.size.height)];
    text.editable = NO;
    text.selectable = YES;
    text.drawsBackground = NO;
    text.autoresizingMask = NSViewWidthSizable;
    text.verticallyResizable = YES;
    text.textContainer.widthTracksTextView = YES;
    text.textContainer.lineFragmentPadding = 0;
    text.font = [NSFont monospacedSystemFontOfSize:13 weight:NSFontWeightRegular];
    text.textColor = NSColor.labelColor;
    scroll.documentView = text;
    [v addSubview:scroll];
    return text;
}
@implementation LDHub {
    LDCoordinator *model;
    NSView *pages[5];
    NSSegmentedControl *tabs, *mode;
    NSMutableDictionary<NSString *, NSControl *> *fields;
    NSTextField *info, *badge, *modeDetails, *matching;
    NSTextView *jobText, *timeline;
    NSButton *rules, *follow, *saveButton, *clear;
    NSDateFormatter *format;
    NSArray *rendered;
}
- (instancetype)initWithCoordinator:(LDCoordinator *)coordinator {
    if ((self = [super init])) {
        model = coordinator;
        fields = [NSMutableDictionary dictionary];
        _window = LDWindow(664, 592, [@"LidDesk · " stringByAppendingString:LDT(@"模块与记录")]);
        NSView *root = _window.contentView;
        NSImageView *sun =
            [NSImageView imageViewWithImage:[NSImage imageWithSystemSymbolName:@"sun.horizon.fill"
                                                      accessibilityDescription:@"LidDesk"]];
        sun.frame = NSMakeRect(23, 540, 37, 34);
        sun.contentTintColor = NSColor.systemOrangeColor;
        sun.symbolConfiguration =
            [NSImageSymbolConfiguration configurationWithPointSize:24 weight:NSFontWeightMedium];
        [root addSubview:sun];
        LDLabel(root, LDT(@"模块与记录"), NSMakeRect(68, 537, 335, 36), 24, NSFontWeightBold);
        badge = LDLabel(root, @"", NSMakeRect(405, 542, 234, 24), 14, NSFontWeightMedium);
        badge.alignment = NSTextAlignmentRight;
        tabs = [NSSegmentedControl segmentedControlWithLabels:@[
            LDT(@"会话"), LDT(@"任务"), LDT(@"条件"), LDT(@"动作"), LDT(@"时间线")
        ]
                                                 trackingMode:NSSegmentSwitchTrackingSelectOne
                                                       target:self
                                                       action:@selector(tabChanged:)];
        tabs.controlSize = NSControlSizeLarge;
        tabs.frame = NSMakeRect(20, 489, 624, 39);
        tabs.segmentDistribution = NSSegmentDistributionFillEqually;
        [root addSubview:tabs];
        for (int i = 0; i < 5; i++) {
            pages[i] = [[NSView alloc] initWithFrame:NSMakeRect(24, 69, 616, 408)];
            [root addSubview:pages[i]];
        }
        [self buildSessions:pages[0]];
        [self buildJobs:pages[1]];
        [self buildRules:pages[2]];
        [self buildActions:pages[3]];
        [self buildHistory:pages[4]];
        info = note(root, @"", 27, 8, 480, 43);
        saveButton = LDButton(root, LDT(@"保存"), self, @selector(save:), NSMakeRect(507, 12, 139, 42));
        saveButton.controlSize = NSControlSizeLarge;
        saveButton.bezelColor = NSColor.controlAccentColor;
        [self loadFields];
        [self selectPage:0];
    }
    return self;
}
- (void)check:(NSString *)key label:(NSString *)name in:(NSView *)v y:(CGFloat)y {
    NSButton *b = [NSButton checkboxWithTitle:name target:self action:@selector(edited:)];
    b.frame = NSMakeRect(16, y, 578, 25);
    fields[key] = b;
    [v addSubview:b];
}
- (NSTextField *)field:(NSString *)key
                 title:(NSString *)name
                    in:(NSView *)v
                     y:(CGFloat)y
           placeholder:(NSString *)placeholder
                 small:(BOOL)small {
    LDLabel(v, name, NSMakeRect(17, y + 1, small ? 210 : 169, 23), 13, NSFontWeightMedium);
    NSTextField *field = [NSTextField textFieldWithString:@""];
    field.frame = small ? NSMakeRect(225, y, 66, 28) : NSMakeRect(188, y, 402, 28);
    field.accessibilityLabel = name;
    field.placeholderString = placeholder;
    field.alignment = small ? NSTextAlignmentCenter : NSTextAlignmentLeft;
    field.target = self;
    field.action = @selector(edited:);
    [v addSubview:field];
    fields[key] = field;
    return field;
}
- (void)buildSessions:(NSView *)v {
    NSView *a = box(v, 270, 137);
    title(a, LDT(@"工作方式"), 98);
    mode = [NSSegmentedControl
        segmentedControlWithLabels:@[ LDT(@"桌面交互"), LDT(@"后台工作"), LDT(@"仅开盖") ]
                      trackingMode:NSSegmentSwitchTrackingSelectOne
                            target:self
                            action:@selector(edited:)];
    mode.frame = NSMakeRect(12, 54, 588, 35);
    mode.controlSize = NSControlSizeLarge;
    mode.segmentDistribution = NSSegmentDistributionFillEqually;
    [a addSubview:mode];
    modeDetails = note(a, @"", 18, 4, 577, 42);
    NSView *b = box(v, 0, 258);
    title(b, LDT(@"电源与时限"), 218);
    [self check:@"acOnly" label:LDT(@"仅在接电时运行，拔掉电源就停止") in:b y:185];
    NSArray *hints = @[
        LDT(@"从开启时的电量计算，0 表示不限制。"), LDT(@"0 为常开，最多 1440 分钟。"),
        LDT(@"0 为关闭。跟踪中的任务会重置空闲时间。")
    ];
    NSArray *titles = @[ LDT(@"电量预算（百分点）"), LDT(@"时长（分钟）"), LDT(@"输入空闲（分钟）") ];
    for (int i = 0; i < 3; i++) {
        CGFloat y = 145 - 40 * i;
        [self field:@[ @"budget", @"minutes", @"idle" ][i]
                  title:titles[i]
                     in:b
                      y:y
            placeholder:@"0"
                  small:YES];
        note(b, hints[i], 307, y - 10, 287, 40);
    }
    note(b, LDT(@"即使没有时限，电量、温度、热压力和故障保护仍然有效。仅限有人照看的通风桌面。"), 18, 10,
         575, 43);
}
- (void)buildJobs:(NSView *)v {
    NSView *a = box(v, 228, 179);
    title(a, LDT(@"本机任务"), 139);
    LDButton(a, LDT(@"接入指南…"), self, @selector(guide:), NSMakeRect(437, 136, 163, 32));
    [self check:@"observe" label:LDT(@"读取 Codex 与 Claude Code 的本地事件") in:a y:107];
    note(a, LDT(@"需要手动接入 Hooks。不保存提示词、文件路径或对话内容。"), 38, 80, 551, 23);
    [self check:@"agents" label:LDT(@"任务运行时自动保活") in:a y:48];
    [self check:@"alert" label:LDT(@"等待操作或任务完成时播放提示音") in:a y:16];
    NSView *b = box(v, 0, 216);
    title(b, LDT(@"当前任务"), 176);
    follow = LDButton(b, LDT(@"跟随当前任务"), self, @selector(follow:), NSMakeRect(395, 172, 205, 35));
    jobText = scrollText(b, NSMakeRect(18, 68, 574, 96));
    note(b, LDT(@"结束后观察 2 分钟。等待输入上限 15 分钟，信号中断标为未知。"), 18, 7, 575, 47);
}
- (void)buildRules:(NSView *)v {
    NSView *a = box(v, 0, 407);
    title(a, LDT(@"自动保活条件"), 367);
    note(a, LDT(@"以下任一条件满足即可触发。先停止当前会话，再手动开启自动化。"), 18, 319, 570, 42);
    [self check:@"acTrigger" label:LDT(@"接入电源") in:a y:292];
    [self check:@"remote" label:LDT(@"远程终端登录期间") in:a y:262];
    [self field:@"app" title:LDT(@"应用标识") in:a y:219 placeholder:@"com.apple.dt.Xcode" small:NO];
    [self field:@"volume" title:LDT(@"外接卷名称") in:a y:180 placeholder:@"Studio SSD" small:NO];
    [self field:@"network" title:LDT(@"接电时的 Wi-Fi") in:a y:141 placeholder:@"Studio Wi-Fi" small:NO];
    [self field:@"hours" title:LDT(@"每天时段") in:a y:102 placeholder:@"09:00-17:00" small:NO];
    note(a, LDT(@"留空表示停用。无法读取网络名称时不触发。手动关闭或触发保护会停用自动化。"), 18, 51, 578,
         43);
    matching = LDLabel(a, @"", NSMakeRect(18, 16, 360, 22), 13, NSFontWeightMedium);
    rules = LDButton(a, LDT(@"开启自动化"), self, @selector(rules:), NSMakeRect(388, 10, 212, 35));
}
- (void)buildActions:(NSView *)v {
    NSView *a = box(v, 265, 142);
    title(a, LDT(@"合盖与开盖"), 106);
    [self check:@"sound" label:LDT(@"合盖并确认工作后播放一声提示音") in:a y:75];
    [self check:@"mute" label:LDT(@"合盖时静音，退出时尝试恢复原设备") in:a y:45];
    [self check:@"powerChime" label:LDT(@"合盖时由 LidDesk 代播系统接电提示音，避免接电触发休眠")
             in:a y:15];
    NSView *b = box(v, 105, 149);
    title(b, LDT(@"快捷指令"), 114);
    [self field:@"closeShortcut"
              title:LDT(@"合盖后运行")
                 in:b
                  y:78
        placeholder:LDT(@"快捷指令名称（可选）")
              small:NO];
    [self field:@"openShortcut"
              title:LDT(@"开盖后运行")
                 in:b
                  y:42
        placeholder:LDT(@"快捷指令名称（可选）")
              small:NO];
    note(b, LDT(@"仅运行你自己信任的快捷指令。外部操作可能无法撤销。"), 18, 6, 576, 29);
    NSView *c = box(v, 0, 94);
    title(c, LDT(@"本地记录"), 62);
    [self check:@"history" label:LDT(@"保留最近 150 条状态变化") in:c y:35];
    note(c, LDT(@"关闭并保存会清空记录。独立的恢复文件和最近一次检测结果不受影响。"), 18, 0, 576, 34);
}
- (void)buildHistory:(NSView *)v {
    NSView *a = box(v, 0, 407);
    title(a, LDT(@"最近活动"), 367);
    clear = LDButton(a, LDT(@"清空记录"), self, @selector(clear:), NSMakeRect(437, 361, 163, 34));
    timeline = scrollText(a, NSMakeRect(18, 12, 577, 335));
    format = [NSDateFormatter new];
    format.dateFormat = @"MM-dd  HH:mm:ss";
}
- (void)loadFields {
    NSDictionary *s = model.settings;
    for (NSString *key in fields) {
        NSControl *field = fields[key];
        if ([field isKindOfClass:NSButton.class])
            [(NSButton *)field setState:[s[key] boolValue]];
        else
            field.stringValue = [s[key] description];
    }
    mode.selectedSegment = [modes() indexOfObject:s[@"mode"]];
    [self edited:nil];
}
- (void)edited:(id)sender {
    info.stringValue = @"";
    if (sender == fields[@"agents"] && [(NSButton *)sender state])
        [(NSButton *)fields[@"observe"] setState:NSControlStateValueOn];
    if (sender == fields[@"observe"] && ![(NSButton *)sender state])
        [(NSButton *)fields[@"agents"] setState:NSControlStateValueOff];
    if (sender == fields[@"mute"] && [(NSButton *)sender state])
        [(NSButton *)fields[@"sound"] setState:NSControlStateValueOff];
    if (sender == fields[@"sound"] && [(NSButton *)sender state])
        [(NSButton *)fields[@"mute"] setState:NSControlStateValueOff];
    modeDetails.stringValue = @[
        LDT(@"保持内屏渲染。合盖时账户可能保持解锁。开盖请求锁屏。"),
        LDT(@"合盖后请求锁屏。允许显示器正常休眠，图形操作可能暂停。"),
        LDT(@"仅阻止开盖时的系统空闲睡眠。合盖后退出，不改变合盖行为。")
    ][mode.selectedSegment];
}
- (BOOL)apply {
    NSMutableDictionary *s = [@{@"mode" : modes()[mode.selectedSegment]} mutableCopy];
    for (NSString *key in fields) {
        NSControl *field = fields[key];
        if ([field isKindOfClass:NSButton.class])
            s[key] = @([(NSButton *)field state] == NSControlStateValueOn);
        else {
            NSString *v = [field.stringValue
                stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
            if ([@[ @"minutes", @"idle", @"budget" ] containsObject:key]) {
                if (!v.length)
                    v = @"0";
                s[key] = [@(v.intValue).stringValue isEqual:v] ? @(v.intValue) : @(-1);
            } else
                s[key] = v;
        }
    }
    if (!LDValidSettings(s)) {
        info.stringValue = LDT(@"请检查数值、时段和任务开关。");
        return NO;
    }
    if (![model configure:s]) {
        info.stringValue = LDT(@"先关闭自动化或结束跟随，再修改相关设置。");
        return NO;
    }
    info.stringValue = LDT(@"已保存。会话和动作设置从下次启动会话起生效。");
    return YES;
}
- (void)guide:(id)sender {
    NSURL *u = [NSBundle.mainBundle URLForResource:@"Integration" withExtension:@"html"];
    if (u)
        [NSWorkspace.sharedWorkspace openURL:u];
}
- (void)save:(id)sender {
    [self apply];
}
- (void)clear:(id)sender {
    [model eraseHistory];
    [self update];
}
- (void)follow:(id)sender {
    if ([model followCurrent])
        info.stringValue = LDT(@"跟随任务中");
    [self update];
}
- (void)rules:(id)sender {
    if (model.automatic) {
        [model setRulesEnabled:NO];
        info.stringValue = LDT(@"自动化已关闭");
    } else if ([self apply] && ![model setRulesEnabled:YES])
        info.stringValue = LDT(@"请先停止会话，选择有效条件并检查设备状态。");
    [self update];
}
- (void)tabChanged:(id)sender {
    [self selectPage:tabs.selectedSegment];
}
- (void)selectPage:(NSInteger)i {
    if (i < 0 || i >= 5)
        return;
    tabs.selectedSegment = i;
    for (int j = 0; j < 5; j++)
        pages[j].hidden = i != j;
    saveButton.hidden = i == 4;
    info.stringValue = @"";
    [self update];
}
- (void)show {
    if (!_window.visible)
        [self loadFields];
    [self update];
    [NSApp activate];
    [_window makeKeyAndOrderFront:nil];
}
- (void)update {
    BOOL active = ![model.owner isEqual:@"none"];
    badge.stringValue = model.following   ? LDT(@"跟随任务中")
                        : active          ? LDT(@"会话已开启")
                        : model.automatic ? LDT(@"规则待命")
                                          : LDT(@"待机");
    badge.textColor = active ? NSColor.systemTealColor : NSColor.secondaryLabelColor;
    rules.title = model.automatic ? LDT(@"停止自动化") : LDT(@"开启自动化");
    rules.enabled = model.automatic || !active;
    matching.stringValue = !model.automatic                ? LDT(@"自动化已关闭")
                           : model.matches.count || active ? LDT(@"条件已满足")
                                                           : LDT(@"自动化已开启，正在等待条件");
    follow.enabled = active && model.tasks.activeCount > 0 && !model.following;
    if (tabs.selectedSegment == 1) {
        NSMutableArray *lines = [NSMutableArray array];
        for (NSDictionary *r in model.tasks.publicRows) {
            [lines addObject:[NSString stringWithFormat:@"#%-3ld  %@    ·    %@    ·    %@s%@",
                                                        [r[@"number"] longValue], phrase(r[@"source"]),
                                                        phrase(r[@"state"]), r[@"age"],
                                                        [r[@"children"] intValue]
                                                            ? [NSString stringWithFormat:@"   +%@",
                                                                                         r[@"children"]]
                                                            : @""]];
        }
        NSString *string = lines.count ? [lines componentsJoinedByString:@"\n\n"]
                                       : LDT(@"还没有任务。可使用 liddesk run 或接入事件。");
        if (![jobText.string isEqual:string])
            jobText.string = string;
    }
    if (tabs.selectedSegment == 4 && rendered != model.history) {
        rendered = model.history;
        clear.enabled = rendered.count > 0;
        NSMutableArray *lines = [NSMutableArray array];
        for (NSDictionary *r in rendered.reverseObjectEnumerator) {
            NSString *time =
                [format stringFromDate:[NSDate dateWithTimeIntervalSince1970:[r[@"time"] doubleValue]]];
            NSString *state = [r[@"event"] isEqual:@"waiting"] && [r[@"source"] isEqual:@"system"]
                                  ? LDT(@"锁屏暂停")
                                  : phrase(r[@"event"]);
            NSString *why = phrase(r[@"reason"]);
            [lines
                addObject:[NSString
                              stringWithFormat:@"%@   %@   %@%@%@", time, phrase(r[@"source"]), state,
                                               why.length ? [@" · " stringByAppendingString:why] : @"",
                                               [r[@"battery"] intValue] > 0
                                                   ? [NSString stringWithFormat:@"   %@%%", r[@"battery"]]
                                                   : @""]];
        }
        timeline.string = lines.count ? [lines componentsJoinedByString:@"\n\n"] : LDT(@"暂无事件");
    }
}
@end
