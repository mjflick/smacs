#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#import <mach-o/dyld.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include <stdio.h>
#include "ui.h"

/* Exported by lib/Smacs/Term.strada */
extern int smacs_vt_get_dims(int64_t vt_ptr, int *rows, int *cols, int *cur_r, int *cur_c, int *cursor_hidden);
extern const char *smacs_vt_get_cell(int64_t vt_ptr, int r, int c, uint32_t *fg, uint32_t *bg, uint8_t *attr);

/* -------------------------------------------------------------------------
 * Key / Open-File queues
 * ------------------------------------------------------------------------- */

#define SMACS_KEY_Q_CAP 512
typedef struct {
    char bytes[64];
    int len;
} SmacsKeyItem;

static SmacsKeyItem g_key_q[SMACS_KEY_Q_CAP];
static int g_key_head = 0;
static int g_key_count = 0;

static void push_key_bytes(const char *data, int len) {
    if (!data || len <= 0 || len > 64) return;
    if (g_key_count >= SMACS_KEY_Q_CAP) {
        g_key_head = (g_key_head + 1) % SMACS_KEY_Q_CAP;
        g_key_count--;
    }
    int idx = (g_key_head + g_key_count) % SMACS_KEY_Q_CAP;
    memcpy(g_key_q[idx].bytes, data, (size_t)len);
    g_key_q[idx].len = len;
    g_key_count++;
}

static void push_key_cstr(const char *s) {
    if (!s) return;
    int len = (int)strlen(s);
    if (len > 0) push_key_bytes(s, len);
}

#define SMACS_OPEN_Q_CAP 64
static char *g_open_q[SMACS_OPEN_Q_CAP];
static int g_open_head = 0;
static int g_open_count = 0;

static void push_open_file(const char *path) {
    if (!path || !*path) return;
    if (g_open_count >= SMACS_OPEN_Q_CAP) {
        free(g_open_q[g_open_head]);
        g_open_q[g_open_head] = NULL;
        g_open_head = (g_open_head + 1) % SMACS_OPEN_Q_CAP;
        g_open_count--;
    }
    int idx = (g_open_head + g_open_count) % SMACS_OPEN_Q_CAP;
    g_open_q[idx] = strdup(path);
    g_open_count++;
}

int smacs_mac_pop_key(char *out_buf, int max_len) {
    if (!out_buf || max_len <= 0 || g_key_count <= 0) return 0;
    SmacsKeyItem *it = &g_key_q[g_key_head];
    int n = it->len < max_len ? it->len : max_len;
    memcpy(out_buf, it->bytes, (size_t)n);
    g_key_head = (g_key_head + 1) % SMACS_KEY_Q_CAP;
    g_key_count--;
    return n;
}

const char *smacs_mac_pop_open_file(void) {
    static char ret_buf[4096];
    if (g_open_count <= 0) return NULL;
    char *p = g_open_q[g_open_head];
    g_open_q[g_open_head] = NULL;
    g_open_head = (g_open_head + 1) % SMACS_OPEN_Q_CAP;
    g_open_count--;
    if (!p) return NULL;
    snprintf(ret_buf, sizeof(ret_buf), "%s", p);
    free(p);
    return ret_buf;
}

static int g_scroll_steps = 0;
static int g_scroll_col = 1;
static int g_scroll_row = 1;

int smacs_mac_pop_scroll(int *out_col, int *out_row) {
    if (out_col) *out_col = g_scroll_col;
    if (out_row) *out_row = g_scroll_row;
    int s = g_scroll_steps;
    g_scroll_steps = 0;
    return s;
}

/* -------------------------------------------------------------------------
 * Executable directory, app icon, window state, clipboard
 * ------------------------------------------------------------------------- */

const char *smacs_mac_exe_dir(void) {
    static char dir_buf[4096];
    char raw[4096];
    uint32_t sz = (uint32_t)sizeof(raw);
    if (_NSGetExecutablePath(raw, &sz) != 0) {
        return "";
    }
    char resolved[4096];
    const char *src = realpath(raw, resolved) ? resolved : raw;
    snprintf(dir_buf, sizeof(dir_buf), "%s", src);
    char *slash = strrchr(dir_buf, '/');
    if (slash) {
        if (slash == dir_buf) slash[1] = '\0';
        else *slash = '\0';
    } else {
        dir_buf[0] = '\0';
    }
    return dir_buf;
}

void smacs_mac_set_app_icon(const char *icns_path) {
    if (!icns_path || !*icns_path) return;
    @autoreleasepool {
        NSString *p = [NSString stringWithUTF8String:icns_path];
        NSImage *img = [[NSImage alloc] initWithContentsOfFile:p];
        if (img) {
            [NSApp setApplicationIconImage:img];
            [img release];
        }
    }
}

void smacs_mac_set_window_edited(int64_t ui_win_ptr, int edited) {
    if (!ui_win_ptr) return;
    @autoreleasepool {
        NSWindow *w = (NSWindow *)(uintptr_t)uiControlHandle(uiControl((uiWindow *)(intptr_t)ui_win_ptr));
        if (w) {
            [w setDocumentEdited:(edited ? YES : NO)];
        }
    }
}

char *smacs_mac_clipboard_get(void) {
    @autoreleasepool {
        NSPasteboard *pb = [NSPasteboard generalPasteboard];
        NSString *s = [pb stringForType:NSPasteboardTypeString];
        if (!s) return strdup("");
        const char *u = [s UTF8String];
        return strdup(u ? u : "");
    }
}

void smacs_mac_clipboard_set(const char *utf8) {
    if (!utf8) return;
    @autoreleasepool {
        NSPasteboard *pb = [NSPasteboard generalPasteboard];
        [pb clearContents];
        NSString *s = [NSString stringWithUTF8String:utf8];
        if (s) {
            [pb setString:s forType:NSPasteboardTypeString];
        }
    }
}

/* -------------------------------------------------------------------------
 * Menu shortcuts & checkmark sync
 * ------------------------------------------------------------------------- */

static NSMenuItem *find_menu_item(const char *menu_title, const char *item_title) {
    NSMenu *mainMenu = [NSApp mainMenu];
    if (!mainMenu || !menu_title || !item_title) return nil;
    NSString *mtitle = [NSString stringWithUTF8String:menu_title];
    NSString *ititle = [NSString stringWithUTF8String:item_title];

    NSMenu *targetSub = nil;
    if ([mtitle isEqualToString:@"App"] && [mainMenu numberOfItems] > 0) {
        targetSub = [[mainMenu itemAtIndex:0] submenu];
    } else {
        for (NSMenuItem *top in [mainMenu itemArray]) {
            if ([[top title] isEqualToString:mtitle] && [top hasSubmenu]) {
                targetSub = [top submenu];
                break;
            }
        }
    }
    if (!targetSub) return nil;

    for (NSMenuItem *mi in [targetSub itemArray]) {
        if ([[mi title] isEqualToString:ititle]) return mi;
    }
    for (NSMenuItem *mi in [targetSub itemArray]) {
        if ([[mi title] hasPrefix:ititle]) return mi;
    }
    return nil;
}

void smacs_mac_set_menu_shortcut(const char *menu_title, const char *item_title,
                                 const char *key_equiv, int shift, int alt, int ctrl) {
    @autoreleasepool {
        NSMenuItem *mi = find_menu_item(menu_title, item_title);
        if (!mi) return;
        NSString *ke = key_equiv ? [NSString stringWithUTF8String:key_equiv] : @"";
        [mi setKeyEquivalent:ke];
        if ([ke length] > 0) {
            NSEventModifierFlags mask = NSEventModifierFlagCommand;
            if (shift) mask |= NSEventModifierFlagShift;
            if (alt)   mask |= NSEventModifierFlagOption;
            if (ctrl)  mask |= NSEventModifierFlagControl;
            [mi setKeyEquivalentModifierMask:mask];
        }
    }
}

void smacs_mac_set_menu_checked(const char *menu_title, const char *item_title, int checked) {
    @autoreleasepool {
        NSMenuItem *mi = find_menu_item(menu_title, item_title);
        if (!mi) return;
        [mi setState:(checked ? NSControlStateValueOn : NSControlStateValueOff)];
    }
}

/* -------------------------------------------------------------------------
 * Appearance, Auto Layout panel constraints, Recent menu, New Window, Print
 * ------------------------------------------------------------------------- */

static volatile int g_clear_recent_flag = 0;

@interface SmacsRecentTarget : NSObject
- (void)recentClicked:(id)sender;
- (void)clearRecentClicked:(id)sender;
@end

@implementation SmacsRecentTarget
- (void)recentClicked:(id)sender {
    if (![sender isKindOfClass:[NSMenuItem class]]) return;
    id rep = [(NSMenuItem *)sender representedObject];
    if ([rep isKindOfClass:[NSString class]]) {
        const char *u = [(NSString *)rep UTF8String];
        if (u && *u) push_open_file(u);
    }
}
- (void)clearRecentClicked:(id)sender {
    (void)sender;
    g_clear_recent_flag = 1;
}
@end

static SmacsRecentTarget *g_recent_target = nil;

void smacs_mac_rebuild_recent_menu(const char *newline_paths) {
    @autoreleasepool {
        NSMenu *mainMenu = [NSApp mainMenu];
        if (!mainMenu) return;
        NSMenu *fileSub = nil;
        for (NSMenuItem *top in [mainMenu itemArray]) {
            if ([[top title] isEqualToString:@"File"] && [top hasSubmenu]) {
                fileSub = [top submenu];
                break;
            }
        }
        if (!fileSub) return;

        if (!g_recent_target) {
            g_recent_target = [[SmacsRecentTarget alloc] init];
        }

        NSMenuItem *recentItem = nil;
        for (NSMenuItem *mi in [fileSub itemArray]) {
            if ([[mi title] isEqualToString:@"Open Recent"]) {
                recentItem = mi;
                break;
            }
        }
        if (!recentItem) {
            NSInteger insertIdx = [fileSub numberOfItems];
            for (NSInteger i = 0; i < [fileSub numberOfItems]; i++) {
                if ([[[fileSub itemAtIndex:i] title] isEqualToString:@"Open Large File..."]) {
                    insertIdx = i + 1;
                    break;
                }
            }
            recentItem = [[[NSMenuItem alloc] initWithTitle:@"Open Recent" action:nil keyEquivalent:@""] autorelease];
            NSMenu *sub = [[[NSMenu alloc] initWithTitle:@"Open Recent"] autorelease];
            [sub setAutoenablesItems:NO];
            [recentItem setSubmenu:sub];
            [fileSub insertItem:recentItem atIndex:insertIdx];
        }

        NSMenu *sub = [recentItem submenu];
        if (!sub) {
            sub = [[[NSMenu alloc] initWithTitle:@"Open Recent"] autorelease];
            [sub setAutoenablesItems:NO];
            [recentItem setSubmenu:sub];
        }
        [sub removeAllItems];

        int count = 0;
        if (newline_paths && *newline_paths) {
            NSString *raw = [NSString stringWithUTF8String:newline_paths];
            NSArray *lines = [raw componentsSeparatedByString:@"\n"];
            for (NSString *p in lines) {
                if ([p length] == 0) continue;
                NSString *base = [p lastPathComponent];
                NSString *dir = [p stringByDeletingLastPathComponent];
                NSString *disp = ([dir length] > 0)
                    ? [NSString stringWithFormat:@"%@ — %@", base, dir]
                    : base;
                NSMenuItem *it = [[[NSMenuItem alloc] initWithTitle:disp
                                                             action:@selector(recentClicked:)
                                                      keyEquivalent:@""] autorelease];
                [it setTarget:g_recent_target];
                [it setRepresentedObject:p];
                [it setEnabled:YES];
                [sub addItem:it];
                count++;
            }
        }
        if (count == 0) {
            NSMenuItem *empty = [[[NSMenuItem alloc] initWithTitle:@"No Recent Files" action:nil keyEquivalent:@""] autorelease];
            [empty setEnabled:NO];
            [sub addItem:empty];
        } else {
            [sub addItem:[NSMenuItem separatorItem]];
            NSMenuItem *clr = [[[NSMenuItem alloc] initWithTitle:@"Clear Menu"
                                                          action:@selector(clearRecentClicked:)
                                                   keyEquivalent:@""] autorelease];
            [clr setTarget:g_recent_target];
            [clr setEnabled:YES];
            [sub addItem:clr];
        }
    }
}

int smacs_mac_pop_clear_recent(void) {
    int v = g_clear_recent_flag;
    g_clear_recent_flag = 0;
    return v;
}

int smacs_mac_is_dark_mode(void) {
    @autoreleasepool {
        if (@available(macOS 10.14, *)) {
            NSAppearance *eff = [NSApp effectiveAppearance];
            if (eff) {
                NSAppearanceName best = [eff bestMatchFromAppearancesWithNames:@[
                    NSAppearanceNameAqua,
                    NSAppearanceNameDarkAqua
                ]];
                if (best && [best isEqualToString:NSAppearanceNameDarkAqua]) {
                    return 1;
                }
            }
        }
        return 0;
    }
}

void smacs_mac_set_fixed_height(int64_t ui_ctrl, double h) {
    if (!ui_ctrl) return;
    @autoreleasepool {
        id obj = (id)(uintptr_t)uiControlHandle(uiControl((void *)(intptr_t)ui_ctrl));
        if (obj && [obj isKindOfClass:[NSView class]]) {
            NSView *v = (NSView *)obj;
            [[v heightAnchor] constraintEqualToConstant:(CGFloat)h].active = YES;
        }
    }
}

void smacs_mac_set_fixed_width(int64_t ui_ctrl, double w) {
    if (!ui_ctrl) return;
    @autoreleasepool {
        id obj = (id)(uintptr_t)uiControlHandle(uiControl((void *)(intptr_t)ui_ctrl));
        if (obj && [obj isKindOfClass:[NSView class]]) {
            NSView *v = (NSView *)obj;
            [[v widthAnchor] constraintEqualToConstant:(CGFloat)w].active = YES;
        }
    }
}

void smacs_mac_launch_new_window(void) {
    @autoreleasepool {
        char raw[4096];
        uint32_t sz = (uint32_t)sizeof(raw);
        if (_NSGetExecutablePath(raw, &sz) != 0) return;
        char resolved[4096];
        const char *exe = realpath(raw, resolved) ? resolved : raw;
        NSString *exeStr = [NSString stringWithUTF8String:exe];
        if (!exeStr) return;
        [NSTask launchedTaskWithLaunchPath:exeStr arguments:@[@"--new-window"]];
    }
}

/* -------------------------------------------------------------------------
 * AppDelegate Finder hooks + Window Drag&Drop + NSEvent monitors
 * ------------------------------------------------------------------------- */

static NSWindow *g_main_win = nil;
static NSView *g_area_view = nil;
static id g_key_mon = nil;
static id g_scroll_mon = nil;
static double g_cell_w = 8.4;
static double g_cell_h = 17.0;
static double g_pad_x = 8.0;
static double g_pad_y = 6.0;
static double g_scroll_accum = 0.0;
static int g_find_open = 0;
static volatile int g_find_esc_flag = 0;
static volatile int g_find_enter_flag = 0;

void smacs_mac_focus_area(void) {
    @autoreleasepool {
        if (g_main_win && g_area_view) {
            [g_main_win makeFirstResponder:g_area_view];
        }
    }
}

void smacs_mac_focus_entry(int64_t ui_entry_ptr) {
    if (!ui_entry_ptr) return;
    @autoreleasepool {
        NSTextField *fld = (NSTextField *)(uintptr_t)uiControlHandle(uiControl((uiEntry *)(intptr_t)ui_entry_ptr));
        if (!fld || !g_main_win) return;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (g_main_win && fld) {
                [g_main_win makeFirstResponder:fld];
                [fld selectText:nil];
            }
        });
    }
}

void smacs_mac_set_find_open(int open) {
    g_find_open = open ? 1 : 0;
}

int smacs_mac_pop_find_esc(void) {
    int v = g_find_esc_flag;
    g_find_esc_flag = 0;
    return v;
}

int smacs_mac_pop_find_enter(void) {
    int v = g_find_enter_flag;
    g_find_enter_flag = 0;
    return v;
}

static NSDragOperation smacs_win_dragging_entered(id self, SEL _cmd, id<NSDraggingInfo> sender) {
    (void)self; (void)_cmd;
    NSPasteboard *pb = [sender draggingPasteboard];
    if ([pb canReadObjectForClasses:@[[NSURL class]] options:@{ NSPasteboardURLReadingFileURLsOnlyKey: @YES }]) {
        return NSDragOperationCopy;
    }
    return NSDragOperationNone;
}

static BOOL smacs_win_perform_drag(id self, SEL _cmd, id<NSDraggingInfo> sender) {
    (void)self; (void)_cmd;
    NSPasteboard *pb = [sender draggingPasteboard];
    NSArray *urls = [pb readObjectsForClasses:@[[NSURL class]] options:@{ NSPasteboardURLReadingFileURLsOnlyKey: @YES }];
    if (!urls || [urls count] == 0) return NO;
    for (NSURL *u in urls) {
        NSString *p = [u path];
        if (p && [p length] > 0) {
            const char *cstr = [p UTF8String];
            if (cstr) push_open_file(cstr);
        }
    }
    return YES;
}

static BOOL smacs_app_open_file(id self, SEL _cmd, NSApplication *app, NSString *filename) {
    (void)self; (void)_cmd; (void)app;
    if (filename) {
        const char *u = [filename UTF8String];
        if (u) push_open_file(u);
    }
    return YES;
}

static void smacs_app_open_files(id self, SEL _cmd, NSApplication *app, NSArray *filenames) {
    (void)self; (void)_cmd; (void)app;
    for (NSString *fn in filenames) {
        const char *u = [fn UTF8String];
        if (u) push_open_file(u);
    }
    [NSApp replyToOpenOrPrint:NSApplicationDelegateReplySuccess];
}

void smacs_mac_install_hooks(int64_t ui_win_ptr, int64_t ui_area_ptr) {
    @autoreleasepool {
        if (ui_win_ptr) {
            g_main_win = (NSWindow *)(uintptr_t)uiControlHandle(uiControl((uiWindow *)(intptr_t)ui_win_ptr));
        }
        if (ui_area_ptr) {
            g_area_view = (NSView *)(uintptr_t)uiControlHandle(uiControl((uiArea *)(intptr_t)ui_area_ptr));
        }
        if (g_main_win && g_area_view) {
            [g_main_win makeFirstResponder:g_area_view];
        }
        if (g_main_win) {
            [g_main_win registerForDraggedTypes:@[NSPasteboardTypeFileURL]];
            Class wcls = object_getClass(g_main_win);
            if (wcls) {
                class_replaceMethod(wcls, @selector(draggingEntered:),
                                    (IMP)smacs_win_dragging_entered, "Q@:@");
                class_replaceMethod(wcls, @selector(performDragOperation:),
                                    (IMP)smacs_win_perform_drag, "B@:@");
            }
        }

        id del = [NSApp delegate];
        if (del) {
            Class cls = object_getClass(del);
            if (cls) {
                class_replaceMethod(cls, @selector(application:openFile:),
                                    (IMP)smacs_app_open_file, "B@:@@");
                class_replaceMethod(cls, @selector(application:openFiles:),
                                    (IMP)smacs_app_open_files, "v@:@@");
            }
        }

        if (!g_key_mon) {
            g_key_mon = [NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskKeyDown
                handler:^NSEvent *(NSEvent *event) {
                    if (!g_main_win || [event window] != g_main_win) return event;
                    id fr = [g_main_win firstResponder];
                    unsigned short kc = [event keyCode];
                    NSEventModifierFlags flags = [event modifierFlags];
                    BOOL hasCmd   = (flags & NSEventModifierFlagCommand) != 0;
                    BOOL hasCtrl  = (flags & NSEventModifierFlagControl) != 0;
                    BOOL hasAlt   = (flags & NSEventModifierFlagOption) != 0;
                    BOOL hasShift = (flags & NSEventModifierFlagShift) != 0;

                    BOOL isTextInput = (fr && ([fr isKindOfClass:[NSTextView class]] ||
                                               [fr isKindOfClass:[NSTextField class]]));
                    if (isTextInput) {
                        if (g_find_open) {
                            if (kc == 53) {
                                g_find_esc_flag = 1;
                                if (g_area_view) [g_main_win makeFirstResponder:g_area_view];
                                return nil;
                            }
                            if (kc == 36 || kc == 76) {
                                g_find_enter_flag = hasShift ? -1 : 1;
                                return nil;
                            }
                            if (hasCmd && !hasCtrl && !hasAlt && kc == 5) {
                                g_find_enter_flag = hasShift ? -1 : 1;
                                return nil;
                            }
                            if (hasCmd && !hasCtrl && !hasAlt && !hasShift && kc == 3) {
                                g_find_enter_flag = 2;
                                return nil;
                            }
                        }
                        return event;
                    }

                    if (hasCmd) {
                        if (!hasCtrl && !hasAlt && !hasShift && kc == 3) {
                            g_find_enter_flag = 2;
                            return nil;
                        }
                        if (!hasCtrl && !hasAlt && kc == 5 && g_find_open) {
                            g_find_enter_flag = hasShift ? -1 : 1;
                            return nil;
                        }
                        /* Let Ctrl+Cmd+F (fullscreen) & menu shortcuts pass to AppKit */
                        if (kc == 123) { push_key_cstr("\x01"); return nil; }      /* Cmd+Left -> C-a */
                        if (kc == 124) { push_key_cstr("\x05"); return nil; }      /* Cmd+Right -> C-e */
                        if (kc == 126) { push_key_cstr("\x1b<"); return nil; }     /* Cmd+Up -> M-< */
                        if (kc == 125) { push_key_cstr("\x1b>"); return nil; }     /* Cmd+Down -> M-> */
                        if (kc == 51)  { push_key_cstr("\x1b\x7f"); return nil; }  /* Cmd+Bksp -> M-Bksp */
                        return event;
                    }

                    /* Special non-character keycodes */
                    if (kc == 36 || kc == 76) { push_key_cstr("\r"); return nil; }
                    if (kc == 48) {
                        push_key_cstr(hasAlt ? "\x1b\t" : "\t");
                        return nil;
                    }
                    if (kc == 51) {
                        push_key_cstr(hasAlt ? "\x1b\x7f" : "\x7f");
                        return nil;
                    }
                    if (kc == 117) { push_key_cstr("\x1b[3~"); return nil; }
                    if (kc == 53)  { push_key_cstr("\x1b"); return nil; }

                    /* Arrow keys */
                    if (kc >= 123 && kc <= 126) {
                        char dir = 'A';
                        if (kc == 123) dir = 'D';
                        else if (kc == 124) dir = 'C';
                        else if (kc == 125) dir = 'B';
                        else if (kc == 126) dir = 'A';
                        char seq[16];
                        if (hasCtrl)       snprintf(seq, sizeof(seq), "\x1b[1;5%c", dir);
                        else if (hasAlt)   snprintf(seq, sizeof(seq), "\x1b[1;3%c", dir);
                        else if (hasShift) snprintf(seq, sizeof(seq), "\x1b[1;2%c", dir);
                        else               snprintf(seq, sizeof(seq), "\x1b[%c", dir);
                        push_key_cstr(seq);
                        return nil;
                    }

                    if (kc == 115) { push_key_cstr(hasShift ? "\x1b[1;2H" : "\x1b[H"); return nil; }
                    if (kc == 119) { push_key_cstr(hasShift ? "\x1b[1;2F" : "\x1b[F"); return nil; }
                    if (kc == 116) { push_key_cstr("\x1b[5~"); return nil; }
                    if (kc == 121) { push_key_cstr("\x1b[6~"); return nil; }

                    NSString *charsNoMod = [event charactersIgnoringModifiers];
                    const char *rawNoMod = charsNoMod ? [charsNoMod UTF8String] : "";

                    if (hasCtrl) {
                        if (kc == 49 || (rawNoMod && rawNoMod[0] == ' ' && rawNoMod[1] == '\0')) {
                            char z = 0;
                            push_key_bytes(&z, 1); /* C-SPC */
                            return nil;
                        }
                        if (rawNoMod && rawNoMod[0] != '\0') {
                            unsigned char ch = (unsigned char)rawNoMod[0];
                            if (ch >= 'a' && ch <= 'z') {
                                char c = (char)(ch - 'a' + 1);
                                push_key_bytes(&c, 1);
                                return nil;
                            }
                            if (ch >= 'A' && ch <= 'Z') {
                                char c = (char)(ch - 'A' + 1);
                                push_key_bytes(&c, 1);
                                return nil;
                            }
                            if (ch == '_' || ch == '/' || ch == '-') {
                                char c = 31; /* C-_ undo */
                                push_key_bytes(&c, 1);
                                return nil;
                            }
                            if (ch == '[') { char c = 27; push_key_bytes(&c, 1); return nil; }
                            if (ch == '\\') { char c = 28; push_key_bytes(&c, 1); return nil; }
                            if (ch == ']') { char c = 29; push_key_bytes(&c, 1); return nil; }
                        }
                        return nil;
                    }

                    if (hasAlt) {
                        if (rawNoMod && rawNoMod[0] >= 32 && rawNoMod[0] <= 126 && rawNoMod[1] == '\0') {
                            char seq[3] = { 27, rawNoMod[0], 0 };
                            push_key_bytes(seq, 2);
                            return nil;
                        }
                    }

                    NSString *chars = [event characters];
                    if (chars && [chars length] > 0) {
                        const char *u = [chars UTF8String];
                        if (u && u[0] != '\0') {
                            push_key_cstr(u);
                            return nil;
                        }
                    }
                    return event;
                }];
        }

        if (!g_scroll_mon) {
            g_scroll_mon = [NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskScrollWheel
                handler:^NSEvent *(NSEvent *event) {
                    if (!g_main_win || !g_area_view || [event window] != g_main_win) return event;
                    NSPoint pt = [g_area_view convertPoint:[event locationInWindow] fromView:nil];
                    if (!NSPointInRect(pt, [g_area_view bounds])) return event;

                    double dy = [event scrollingDeltaY];
                    if (dy == 0.0) return nil;

                    if (![g_area_view isFlipped]) {
                        pt.y = [g_area_view bounds].size.height - pt.y;
                    }
                    int col = (int)((pt.x - g_pad_x) / (g_cell_w > 1.0 ? g_cell_w : 8.4)) + 1;
                    int row = (int)((pt.y - g_pad_y) / (g_cell_h > 1.0 ? g_cell_h : 17.0)) + 1;
                    if (col < 1) col = 1;
                    if (row < 1) row = 1;

                    int steps = 0;
                    if ([event hasPreciseScrollingDeltas]) {
                        g_scroll_accum += dy;
                        while (g_scroll_accum >= 18.0) {
                            steps++;
                            g_scroll_accum -= 18.0;
                        }
                        while (g_scroll_accum <= -18.0) {
                            steps--;
                            g_scroll_accum += 18.0;
                        }
                    } else {
                        steps = (dy > 0) ? 1 : -1;
                    }

                    if (steps != 0) {
                        g_scroll_steps += steps;
                        if (g_scroll_steps > 64) g_scroll_steps = 64;
                        if (g_scroll_steps < -64) g_scroll_steps = -64;
                        g_scroll_col = col;
                        g_scroll_row = row;
                    }
                    return nil;
                }];
        }
    }
}

extern void smacs_mac_comp_cleanup(void);
static void smacs_vt_cache_cleanup(void);

void smacs_mac_remove_hooks(void) {
    @autoreleasepool {
        smacs_vt_cache_cleanup();
        smacs_mac_comp_cleanup();
        g_scroll_steps = 0;
        g_find_enter_flag = 0;
        if (g_key_mon) {
            [NSEvent removeMonitor:g_key_mon];
            g_key_mon = nil;
        }
        if (g_scroll_mon) {
            [NSEvent removeMonitor:g_scroll_mon];
            g_scroll_mon = nil;
        }
        g_main_win = nil;
        g_area_view = nil;
    }
}

void smacs_mac_print_file(const char *filepath, const char *title, const char *font_family, double font_size) {
    if (!filepath || !*filepath) return;
    @autoreleasepool {
        NSString *p = [NSString stringWithUTF8String:filepath];
        NSError *err = nil;
        NSString *text = [NSString stringWithContentsOfFile:p encoding:NSUTF8StringEncoding error:&err];
        if (!text) {
            text = [NSString stringWithContentsOfFile:p encoding:NSISOLatin1StringEncoding error:nil];
        }
        if (!text) return;

        NSPrintInfo *pi = [[NSPrintInfo sharedPrintInfo] copy];
        [pi setHorizontalPagination:NSPrintingPaginationModeFit];
        [pi setVerticalPagination:NSPrintingPaginationModeAutomatic];
        [pi setVerticallyCentered:NO];
        NSSize psz = [pi paperSize];
        CGFloat pw = psz.width - [pi leftMargin] - [pi rightMargin];
        if (pw < 200.0) pw = 468.0;

        NSTextView *tv = [[NSTextView alloc] initWithFrame:NSMakeRect(0.0, 0.0, pw, 100.0)];
        [tv setEditable:NO];
        [tv setVerticallyResizable:YES];
        [tv setHorizontallyResizable:NO];
        [tv setString:text];

        CGFloat fsz = (font_size >= 7.0 && font_size <= 24.0) ? (CGFloat)font_size : 11.0;
        if (fsz > 13.0) fsz = 12.0;
        NSString *ff = (font_family && *font_family) ? [NSString stringWithUTF8String:font_family] : @"Menlo";
        NSFont *font = [NSFont fontWithName:ff size:fsz];
        if (!font) font = [NSFont userFixedPitchFontOfSize:fsz];
        if (font) [tv setFont:font];
        [tv setTextColor:[NSColor blackColor]];
        [tv setBackgroundColor:[NSColor whiteColor]];
        [tv sizeToFit];

        NSPrintOperation *op = [NSPrintOperation printOperationWithView:tv printInfo:pi];
        NSString *jt = (title && *title) ? [NSString stringWithUTF8String:title] : [p lastPathComponent];
        [op setJobTitle:jt];
        if (g_main_win) {
            [op runOperationModalForWindow:g_main_win delegate:nil didRunSelector:NULL contextInfo:NULL];
        } else {
            [op runOperation];
        }
        [tv release];
        [pi release];
    }
}

/* -------------------------------------------------------------------------
 * Theme palettes, tab bar, vertical scrollbar & libui uiDraw VT renderer
 * ------------------------------------------------------------------------- */

typedef struct {
    double bg[3];
    double fg[3];
    double cursor[3];
    double ansi[16][3];
} SmacsTheme;

static const SmacsTheme g_themes[4] = {
    /* 0: Dark Slate (Modern Editor) */
    {
        { 0.082, 0.098, 0.129 },
        { 0.878, 0.902, 0.941 },
        { 0.220, 0.741, 0.973 },
        {
            { 0.118, 0.141, 0.188 }, /* 0 black */
            { 0.937, 0.369, 0.431 }, /* 1 red */
            { 0.290, 0.820, 0.569 }, /* 2 green */
            { 0.961, 0.761, 0.349 }, /* 3 yellow */
            { 0.380, 0.686, 0.965 }, /* 4 blue */
            { 0.761, 0.553, 0.961 }, /* 5 magenta */
            { 0.247, 0.808, 0.867 }, /* 6 cyan */
            { 0.820, 0.851, 0.902 }, /* 7 white */
            { 0.412, 0.463, 0.549 }, /* 8 bright black */
            { 0.980, 0.490, 0.545 }, /* 9 bright red */
            { 0.431, 0.906, 0.682 }, /* 10 bright green */
            { 0.988, 0.835, 0.471 }, /* 11 bright yellow */
            { 0.510, 0.780, 0.992 }, /* 12 bright blue */
            { 0.839, 0.678, 0.992 }, /* 13 bright magenta */
            { 0.400, 0.898, 0.949 }, /* 14 bright cyan */
            { 0.969, 0.980, 0.996 }, /* 15 bright white */
        }
    },
    /* 1: Light Notepad (macOS Native Clean Paper) */
    {
        { 0.988, 0.988, 0.980 },
        { 0.118, 0.133, 0.165 },
        { 0.039, 0.459, 0.890 },
        {
            { 0.145, 0.161, 0.196 }, /* 0 black */
            { 0.780, 0.165, 0.220 }, /* 1 red */
            { 0.110, 0.510, 0.255 }, /* 2 green */
            { 0.635, 0.420, 0.020 }, /* 3 yellow */
            { 0.059, 0.396, 0.788 }, /* 4 blue */
            { 0.549, 0.220, 0.690 }, /* 5 magenta */
            { 0.043, 0.510, 0.573 }, /* 6 cyan */
            { 0.898, 0.910, 0.929 }, /* 7 white */
            { 0.459, 0.494, 0.561 }, /* 8 bright black */
            { 0.863, 0.224, 0.275 }, /* 9 bright red */
            { 0.149, 0.608, 0.322 }, /* 10 bright green */
            { 0.725, 0.494, 0.039 }, /* 11 bright yellow */
            { 0.125, 0.478, 0.878 }, /* 12 bright blue */
            { 0.651, 0.294, 0.788 }, /* 13 bright magenta */
            { 0.067, 0.604, 0.678 }, /* 14 bright cyan */
            { 0.965, 0.973, 0.984 }, /* 15 bright white */
        }
    },
    /* 2: Solarized Dark */
    {
        { 0.000, 0.169, 0.212 },
        { 0.514, 0.580, 0.588 },
        { 0.149, 0.545, 0.824 },
        {
            { 0.027, 0.212, 0.259 },
            { 0.863, 0.196, 0.184 },
            { 0.522, 0.600, 0.000 },
            { 0.710, 0.537, 0.000 },
            { 0.149, 0.545, 0.824 },
            { 0.827, 0.212, 0.510 },
            { 0.165, 0.631, 0.596 },
            { 0.933, 0.910, 0.835 },
            { 0.345, 0.431, 0.459 },
            { 0.796, 0.294, 0.086 },
            { 0.400, 0.529, 0.120 },
            { 0.780, 0.600, 0.100 },
            { 0.396, 0.482, 0.514 },
            { 0.424, 0.443, 0.769 },
            { 0.576, 0.631, 0.631 },
            { 0.992, 0.965, 0.890 },
        }
    },
    /* 3: Solarized Light */
    {
        { 0.992, 0.965, 0.890 },
        { 0.396, 0.482, 0.514 },
        { 0.149, 0.545, 0.824 },
        {
            { 0.027, 0.212, 0.259 },
            { 0.863, 0.196, 0.184 },
            { 0.440, 0.510, 0.000 },
            { 0.650, 0.480, 0.000 },
            { 0.149, 0.545, 0.824 },
            { 0.827, 0.212, 0.510 },
            { 0.165, 0.631, 0.596 },
            { 0.933, 0.910, 0.835 },
            { 0.514, 0.580, 0.588 },
            { 0.796, 0.294, 0.086 },
            { 0.522, 0.600, 0.000 },
            { 0.710, 0.537, 0.000 },
            { 0.345, 0.431, 0.459 },
            { 0.424, 0.443, 0.769 },
            { 0.290, 0.360, 0.390 },
            { 0.992, 0.965, 0.890 },
        }
    }
};

static void decode_vt_color(uint32_t code, int is_fg, const SmacsTheme *th,
                            double *r, double *g, double *b) {
    if (code == 0) {
        const double *src = is_fg ? th->fg : th->bg;
        *r = src[0]; *g = src[1]; *b = src[2];
        return;
    }
    if (code >= 1 && code <= 16) {
        const double *src = th->ansi[code - 1];
        *r = src[0]; *g = src[1]; *b = src[2];
        return;
    }
    if ((code & 0xFF00u) == 0x100u) {
        uint32_t idx = code & 0xFFu;
        if (idx < 16) {
            const double *src = th->ansi[idx];
            *r = src[0]; *g = src[1]; *b = src[2];
        } else if (idx < 232) {
            uint32_t n = idx - 16;
            uint32_t ri = n / 36;
            uint32_t gi = (n / 6) % 6;
            uint32_t bi = n % 6;
            *r = ri ? ((ri * 40 + 55) / 255.0) : 0.0;
            *g = gi ? ((gi * 40 + 55) / 255.0) : 0.0;
            *b = bi ? ((bi * 40 + 55) / 255.0) : 0.0;
        } else {
            double v = ((idx - 232) * 10 + 8) / 255.0;
            *r = v; *g = v; *b = v;
        }
        return;
    }
    if (code & 0x1000000u) {
        *r = ((code >> 16) & 0xFFu) / 255.0;
        *g = ((code >> 8) & 0xFFu) / 255.0;
        *b = (code & 0xFFu) / 255.0;
        return;
    }
    const double *src = is_fg ? th->fg : th->bg;
    *r = src[0]; *g = src[1]; *b = src[2];
}

static void fill_solid_rect(uiDrawContext *ctx, double x, double y, double w, double h,
                            double r, double g, double b, double a) {
    uiDrawPath *p = uiDrawNewPath(uiDrawFillModeWinding);
    uiDrawPathAddRectangle(p, x, y, w, h);
    uiDrawPathEnd(p);
    uiDrawBrush br;
    memset(&br, 0, sizeof(br));
    br.Type = uiDrawBrushTypeSolid;
    br.R = r; br.G = g; br.B = b; br.A = a;
    uiDrawFill(ctx, p, &br);
    uiDrawFreePath(p);
}

void smacs_mac_measure_cell(const char *font_family, double font_size, double *out_w, double *out_h) {
    if (font_size < 8.0) font_size = 14.0;
    uiFontDescriptor base;
    memset(&base, 0, sizeof(base));
    uiLoadControlFont(&base);
    uiFontDescriptor custom = base;
    if (font_family && font_family[0] != '\0') {
        custom.Family = (char *)font_family;
    }
    custom.Size = font_size;

    uiAttributedString *as = uiNewAttributedString("MMMMMMMMMM");
    uiDrawTextLayoutParams params;
    params.String = as;
    params.DefaultFont = &custom;
    params.Width = 10000.0;
    params.Align = uiDrawTextAlignLeft;
    uiDrawTextLayout *tl = uiDrawNewTextLayout(&params);
    double w = 84.0, h = 17.0;
    uiDrawTextLayoutExtents(tl, &w, &h);
    uiDrawFreeTextLayout(tl);
    uiFreeAttributedString(as);
    uiFreeFontDescriptor(&base);

    double cw = w / 10.0;
    double ch = h + 2.0;
    if (cw < 4.0) cw = 8.0;
    if (ch < 8.0) ch = 16.0;
    g_cell_w = cw;
    g_cell_h = ch;
    if (out_w) *out_w = cw;
    if (out_h) *out_h = ch;
}

typedef struct {
    size_t start;
    size_t len;
    double r, g, b, a;
    uint8_t attr;
} SmacsStyleRun;

typedef struct {
    double x, w;
    double r, g, b;
} SmacsBgRun;

typedef struct {
    uint32_t fg;
    uint32_t bg;
    uint8_t attr;
    char bytes[8];
} SmacsCellSnap;

typedef struct {
    int valid;
    int block_cur_c;
    SmacsCellSnap *snap;
    SmacsBgRun *bg_runs;
    int bg_count;
    int bg_cap;
    uiDrawTextLayout *tl;
} SmacsVtRowCache;

static uiFontDescriptor g_vt_base_font;
static int g_vt_base_font_loaded = 0;

static SmacsVtRowCache *g_vt_rows = NULL;
static int g_vt_cache_rows = 0;
static int g_vt_cache_cols = 0;
static int g_vt_cache_theme = -1;
static double g_vt_cache_font_size = 0.0;
static double g_vt_cache_cell_w = 0.0;
static double g_vt_cache_cell_h = 0.0;
static char g_vt_cache_font_family[256];

static void smacs_vt_cache_free_rows(void) {
    if (g_vt_rows) {
        for (int r = 0; r < g_vt_cache_rows; r++) {
            if (g_vt_rows[r].tl) {
                uiDrawFreeTextLayout(g_vt_rows[r].tl);
                g_vt_rows[r].tl = NULL;
            }
            free(g_vt_rows[r].snap);
            free(g_vt_rows[r].bg_runs);
        }
        free(g_vt_rows);
        g_vt_rows = NULL;
    }
    g_vt_cache_rows = 0;
    g_vt_cache_cols = 0;
}

static void smacs_vt_cache_cleanup(void) {
    smacs_vt_cache_free_rows();
    g_vt_cache_theme = -1;
    g_vt_cache_font_size = 0.0;
    g_vt_cache_cell_w = 0.0;
    g_vt_cache_cell_h = 0.0;
    g_vt_cache_font_family[0] = '\0';
    if (g_vt_base_font_loaded) {
        uiFreeFontDescriptor(&g_vt_base_font);
        memset(&g_vt_base_font, 0, sizeof(g_vt_base_font));
        g_vt_base_font_loaded = 0;
    }
}

static void smacs_vt_bg_push(SmacsVtRowCache *rc, double x, double w, double r, double g, double b) {
    if (rc->bg_count >= rc->bg_cap) {
        int ncap = rc->bg_cap > 0 ? rc->bg_cap * 2 : 8;
        SmacsBgRun *nb = (SmacsBgRun *)realloc(rc->bg_runs, sizeof(SmacsBgRun) * (size_t)ncap);
        if (!nb) return;
        rc->bg_runs = nb;
        rc->bg_cap = ncap;
    }
    SmacsBgRun *br = &rc->bg_runs[rc->bg_count++];
    br->x = x; br->w = w; br->r = r; br->g = g; br->b = b;
}

static int resolve_theme_id(int theme_id) {
    if (theme_id == 4) {
        return smacs_mac_is_dark_mode() ? 0 : 1;
    }
    if (theme_id < 0 || theme_id > 3) return 0;
    return theme_id;
}

typedef struct {
    double x0;
    double x1;
    double close_x0;
    double close_x1;
    int buf_idx;
} SmacsTabRect;

static SmacsTabRect g_tab_rects[64];
static int g_tab_count = 0;
static double g_new_tab_x0 = -1.0;
static double g_new_tab_x1 = -1.0;

static int g_sb_sy = 0;
static int g_sb_vis = 1;
static int g_sb_total = 1;

void smacs_mac_set_scroll_info(int sy, int vis_rows, int total_lines) {
    g_sb_sy = sy < 0 ? 0 : sy;
    g_sb_vis = vis_rows < 1 ? 1 : vis_rows;
    g_sb_total = total_lines < 1 ? 1 : total_lines;
}

int smacs_mac_scroll_line_for_y(double y, double area_h) {
    if (g_sb_total <= g_sb_vis || area_h <= 10.0) return 0;
    int max_sy = g_sb_total - g_sb_vis;
    double track_top = 4.0;
    double track_h = area_h - 8.0;
    if (track_h < 10.0) track_h = 10.0;
    double thumb_h = track_h * ((double)g_sb_vis / (double)g_sb_total);
    if (thumb_h < 28.0) thumb_h = 28.0;
    if (thumb_h > track_h) thumb_h = track_h;
    double travel = track_h - thumb_h;
    if (travel <= 1.0) return 0;
    double frac = (y - track_top - thumb_h * 0.5) / travel;
    if (frac < 0.0) frac = 0.0;
    if (frac > 1.0) frac = 1.0;
    return (int)(frac * (double)max_sy + 0.5);
}

void smacs_mac_draw_tabs(int64_t ui_ctx_ptr, double area_w, double area_h,
                         const char *tabs_spec, int active_idx, int theme_id) {
    uiDrawContext *ctx = (uiDrawContext *)(intptr_t)ui_ctx_ptr;
    if (!ctx) return;
    int tid = resolve_theme_id(theme_id);
    const SmacsTheme *th = &g_themes[tid];
    int is_light = (tid == 1 || tid == 3);

    double strip_r = is_light ? (th->bg[0] - 0.06) : (th->bg[0] + 0.035);
    double strip_g = is_light ? (th->bg[1] - 0.06) : (th->bg[1] + 0.035);
    double strip_b = is_light ? (th->bg[2] - 0.06) : (th->bg[2] + 0.035);
    if (strip_r < 0.0) strip_r = 0.0; if (strip_g < 0.0) strip_g = 0.0; if (strip_b < 0.0) strip_b = 0.0;
    if (strip_r > 1.0) strip_r = 1.0; if (strip_g > 1.0) strip_g = 1.0; if (strip_b > 1.0) strip_b = 1.0;

    fill_solid_rect(ctx, 0.0, 0.0, area_w, area_h, strip_r, strip_g, strip_b, 1.0);
    fill_solid_rect(ctx, 0.0, area_h - 1.0, area_w, 1.0,
                    th->fg[0], th->fg[1], th->fg[2], 0.16);

    g_tab_count = 0;
    g_new_tab_x0 = -1.0;
    g_new_tab_x1 = -1.0;

    /* Count tabs first */
    typedef struct {
        int idx;
        int dirty;
        char name[128];
    } TabItem;
    TabItem items[64];
    int ntabs = 0;
    if (tabs_spec && *tabs_spec) {
        const char *p = tabs_spec;
        while (*p && ntabs < 64) {
            const char *tab_end = strchr(p, '\t');
            size_t tlen = tab_end ? (size_t)(tab_end - p) : strlen(p);
            char chunk[256];
            if (tlen >= sizeof(chunk)) tlen = sizeof(chunk) - 1;
            memcpy(chunk, p, tlen);
            chunk[tlen] = '\0';

            char *sep1 = strchr(chunk, '|');
            char *sep2 = sep1 ? strchr(sep1 + 1, '|') : NULL;
            if (sep1 && sep2) {
                *sep1 = '\0';
                *sep2 = '\0';
                items[ntabs].idx = atoi(chunk);
                items[ntabs].dirty = atoi(sep1 + 1);
                snprintf(items[ntabs].name, sizeof(items[ntabs].name), "%s", sep2 + 1);
                ntabs++;
            }
            if (!tab_end) break;
            p = tab_end + 1;
        }
    }

    uiFontDescriptor base;
    memset(&base, 0, sizeof(base));
    uiLoadControlFont(&base);
    uiFontDescriptor tf = base;
    tf.Size = 12.0;

    double avail_w = area_w - 40.0;
    if (avail_w < 90.0) avail_w = 90.0;
    double tab_w = (ntabs > 0) ? (avail_w / (double)ntabs) : 140.0;
    if (tab_w > 190.0) tab_w = 190.0;
    if (tab_w < 84.0) tab_w = 84.0;

    double x = 6.0;
    for (int i = 0; i < ntabs; i++) {
        if (x + 40.0 > area_w - 30.0) break;
        double tw = tab_w;
        if (x + tw > area_w - 32.0) tw = (area_w - 32.0) - x;
        if (tw < 44.0) break;

        int is_act = (items[i].idx == active_idx);
        if (is_act) {
            fill_solid_rect(ctx, x, 2.0, tw - 2.0, area_h - 2.0,
                            th->bg[0], th->bg[1], th->bg[2], 1.0);
            fill_solid_rect(ctx, x, 2.0, tw - 2.0, 2.2,
                            th->cursor[0], th->cursor[1], th->cursor[2], 1.0);
        } else {
            fill_solid_rect(ctx, x + tw - 2.0, 6.0, 1.0, area_h - 12.0,
                            th->fg[0], th->fg[1], th->fg[2], 0.14);
        }

        char label[160];
        if (items[i].dirty) {
            snprintf(label, sizeof(label), "● %s", items[i].name);
        } else {
            snprintf(label, sizeof(label), "%s", items[i].name);
        }
        int max_chars = (int)((tw - 28.0) / 7.0);
        if (max_chars < 3) max_chars = 3;
        if ((int)strlen(label) > max_chars && max_chars > 3) {
            label[max_chars - 1] = '\0';
            strncat(label, "…", sizeof(label) - strlen(label) - 1);
        }

        uiAttributedString *as = uiNewAttributedString(label);
        size_t llen = strlen(label);
        uiAttributedStringSetAttribute(
            as, uiNewColorAttribute(th->fg[0], th->fg[1], th->fg[2], is_act ? 1.0 : 0.65),
            0, llen);
        if (is_act) {
            uiAttributedStringSetAttribute(as, uiNewWeightAttribute(uiTextWeightBold), 0, llen);
        }
        uiDrawTextLayoutParams params;
        params.String = as;
        params.DefaultFont = &tf;
        params.Width = tw - 26.0;
        params.Align = uiDrawTextAlignLeft;
        uiDrawTextLayout *tl = uiDrawNewTextLayout(&params);
        uiDrawText(ctx, tl, x + 8.0, 7.0);
        uiDrawFreeTextLayout(tl);
        uiFreeAttributedString(as);

        /* Close '×' glyph */
        double close_x0 = x + tw - 20.0;
        double close_x1 = x + tw - 2.0;
        uiAttributedString *xs = uiNewAttributedString("×");
        uiAttributedStringSetAttribute(
            xs, uiNewColorAttribute(th->fg[0], th->fg[1], th->fg[2], is_act ? 0.75 : 0.45),
            0, strlen("×"));
        uiDrawTextLayoutParams xp;
        xp.String = xs;
        xp.DefaultFont = &tf;
        xp.Width = 18.0;
        xp.Align = uiDrawTextAlignCenter;
        uiDrawTextLayout *xtl = uiDrawNewTextLayout(&xp);
        uiDrawText(ctx, xtl, close_x0, 7.0);
        uiDrawFreeTextLayout(xtl);
        uiFreeAttributedString(xs);

        g_tab_rects[g_tab_count].x0 = x;
        g_tab_rects[g_tab_count].x1 = x + tw - 2.0;
        g_tab_rects[g_tab_count].close_x0 = close_x0;
        g_tab_rects[g_tab_count].close_x1 = close_x1;
        g_tab_rects[g_tab_count].buf_idx = items[i].idx;
        g_tab_count++;

        x += tw;
    }

    /* '+' New Note button */
    if (x + 26.0 <= area_w) {
        g_new_tab_x0 = x + 4.0;
        g_new_tab_x1 = x + 28.0;
        uiAttributedString *ps = uiNewAttributedString("+");
        uiAttributedStringSetAttribute(
            ps, uiNewColorAttribute(th->fg[0], th->fg[1], th->fg[2], 0.75), 0, 1);
        uiDrawTextLayoutParams pp;
        pp.String = ps;
        pp.DefaultFont = &tf;
        pp.Width = 24.0;
        pp.Align = uiDrawTextAlignCenter;
        uiDrawTextLayout *ptl = uiDrawNewTextLayout(&pp);
        uiDrawText(ctx, ptl, g_new_tab_x0, 6.0);
        uiDrawFreeTextLayout(ptl);
        uiFreeAttributedString(ps);
    }

    uiFreeFontDescriptor(&base);
}

int smacs_mac_tab_hit(double x, double y, int *out_action) {
    (void)y;
    if (out_action) *out_action = 0;
    if (g_new_tab_x0 >= 0.0 && x >= g_new_tab_x0 && x <= g_new_tab_x1) {
        if (out_action) *out_action = 3;
        return 0;
    }
    for (int i = 0; i < g_tab_count; i++) {
        if (x >= g_tab_rects[i].x0 && x <= g_tab_rects[i].x1) {
            if (x >= g_tab_rects[i].close_x0 && x <= g_tab_rects[i].close_x1) {
                if (out_action) *out_action = 2;
            } else {
                if (out_action) *out_action = 1;
            }
            return g_tab_rects[i].buf_idx;
        }
    }
    return -1;
}

void smacs_mac_draw_vt(int64_t ui_ctx_ptr, int64_t vt_ptr, double area_w, double area_h,
                       const char *font_family, double font_size,
                       int theme_id, int cursor_style, int blink_on) {
    uiDrawContext *ctx = (uiDrawContext *)(intptr_t)ui_ctx_ptr;
    if (!ctx) return;
    theme_id = resolve_theme_id(theme_id);
    const SmacsTheme *th = &g_themes[theme_id];

    /* Fill entire canvas background */
    fill_solid_rect(ctx, 0.0, 0.0, area_w, area_h, th->bg[0], th->bg[1], th->bg[2], 1.0);

    int rows = 0, cols = 0, cur_r = 0, cur_c = 0, cursor_hidden = 0;
    if (!smacs_vt_get_dims(vt_ptr, &rows, &cols, &cur_r, &cur_c, &cursor_hidden)) {
        return;
    }
    if (rows <= 0 || cols <= 0) return;

    double cw = g_cell_w;
    double ch = g_cell_h;
    if (cw < 4.0 || ch < 8.0) {
        smacs_mac_measure_cell(font_family, font_size, &cw, &ch);
    }
    double px = g_pad_x;
    double py = g_pad_y;

    if (!g_vt_base_font_loaded) {
        memset(&g_vt_base_font, 0, sizeof(g_vt_base_font));
        uiLoadControlFont(&g_vt_base_font);
        g_vt_base_font_loaded = 1;
    }
    uiFontDescriptor custom = g_vt_base_font;
    const char *ff_name = (font_family && font_family[0] != '\0') ? font_family : "";
    if (ff_name[0] != '\0') {
        custom.Family = (char *)ff_name;
    }
    double fsize = (font_size >= 8.0) ? font_size : 14.0;
    custom.Size = fsize;

    if (!g_vt_rows || g_vt_cache_rows != rows || g_vt_cache_cols != cols ||
        g_vt_cache_theme != theme_id || g_vt_cache_font_size != fsize ||
        g_vt_cache_cell_w != cw || g_vt_cache_cell_h != ch ||
        strncmp(g_vt_cache_font_family, ff_name, sizeof(g_vt_cache_font_family) - 1) != 0) {
        smacs_vt_cache_free_rows();
        g_vt_rows = (SmacsVtRowCache *)calloc((size_t)rows, sizeof(SmacsVtRowCache));
        if (!g_vt_rows) return;
        g_vt_cache_rows = rows;
        g_vt_cache_cols = cols;
        g_vt_cache_theme = theme_id;
        g_vt_cache_font_size = fsize;
        g_vt_cache_cell_w = cw;
        g_vt_cache_cell_h = ch;
        snprintf(g_vt_cache_font_family, sizeof(g_vt_cache_font_family), "%s", ff_name);
    }

    SmacsCellSnap *row_snap = (SmacsCellSnap *)malloc(sizeof(SmacsCellSnap) * (size_t)cols);
    SmacsStyleRun *runs = (SmacsStyleRun *)malloc(sizeof(SmacsStyleRun) * (size_t)(cols + 2));
    if (!row_snap || !runs) {
        free(row_snap);
        free(runs);
        return;
    }

    int show_cursor = (!cursor_hidden && blink_on);

    for (int r = 0; r < rows; r++) {
        double ry = py + (double)r * ch;
        if (ry > area_h) break;

        int block_cur_c = (show_cursor && cursor_style == 1 && r == cur_r && cur_c >= 0 && cur_c < cols)
            ? cur_c : -1;

        /* Single pass snapshot of row cells (zeroed so padding/tail bytes are deterministic for memcmp) */
        memset(row_snap, 0, sizeof(SmacsCellSnap) * (size_t)cols);
        for (int c = 0; c < cols; c++) {
            uint32_t fg = 0, bg = 0;
            uint8_t attr = 0;
            const char *g = smacs_vt_get_cell(vt_ptr, r, c, &fg, &bg, &attr);
            SmacsCellSnap *cs = &row_snap[c];
            cs->fg = fg;
            cs->bg = bg;
            cs->attr = attr;
            if (g && g[0]) {
                size_t gl = strnlen(g, 7);
                memcpy(cs->bytes, g, gl);
                cs->bytes[gl] = '\0';
            } else {
                cs->bytes[0] = ' ';
                cs->bytes[1] = '\0';
            }
        }

        SmacsVtRowCache *rc = &g_vt_rows[r];
        int cache_hit = (rc->valid && rc->snap && rc->block_cur_c == block_cur_c &&
                         memcmp(rc->snap, row_snap, sizeof(SmacsCellSnap) * (size_t)cols) == 0);

        if (!cache_hit) {
            if (!rc->snap) {
                rc->snap = (SmacsCellSnap *)malloc(sizeof(SmacsCellSnap) * (size_t)cols);
            }
            if (rc->snap) {
                memcpy(rc->snap, row_snap, sizeof(SmacsCellSnap) * (size_t)cols);
            }
            if (rc->tl) {
                uiDrawFreeTextLayout(rc->tl);
                rc->tl = NULL;
            }
            rc->bg_count = 0;
            rc->block_cur_c = block_cur_c;

            /* 1. Coalesce non-default cell background rectangles */
            int run_start_c = -1;
            double run_bg_r = 0, run_bg_g = 0, run_bg_b = 0;
            int has_bg_run = 0;
            int has_visible_glyph = 0;

            for (int c = 0; c < cols; c++) {
                const SmacsCellSnap *cs = &row_snap[c];
                double fr, fg_c, fb, br, bg_c, bb;
                decode_vt_color(cs->fg, 1, th, &fr, &fg_c, &fb);
                decode_vt_color(cs->bg, 0, th, &br, &bg_c, &bb);
                if (cs->attr & 0x10) { /* SMACS_VT_ATTR_REV */
                    double tr = fr, tg = fg_c, tb = fb;
                    fr = br; fg_c = bg_c; fb = bb;
                    br = tr; bg_c = tg; bb = tb;
                }
                if (c == block_cur_c) {
                    br = th->cursor[0];
                    bg_c = th->cursor[1];
                    bb = th->cursor[2];
                }
                if (!(cs->bytes[0] == ' ' && cs->bytes[1] == '\0') || (cs->attr & 0x08)) {
                    has_visible_glyph = 1;
                }

                int is_default_bg = (br == th->bg[0] && bg_c == th->bg[1] && bb == th->bg[2]);
                if (!is_default_bg) {
                    if (has_bg_run && br == run_bg_r && bg_c == run_bg_g && bb == run_bg_b) {
                        /* continue run */
                    } else {
                        if (has_bg_run) {
                            smacs_vt_bg_push(rc, px + (double)run_start_c * cw,
                                             (double)(c - run_start_c) * cw + 0.5,
                                             run_bg_r, run_bg_g, run_bg_b);
                        }
                        run_start_c = c;
                        run_bg_r = br; run_bg_g = bg_c; run_bg_b = bb;
                        has_bg_run = 1;
                    }
                } else if (has_bg_run) {
                    smacs_vt_bg_push(rc, px + (double)run_start_c * cw,
                                     (double)(c - run_start_c) * cw + 0.5,
                                     run_bg_r, run_bg_g, run_bg_b);
                    has_bg_run = 0;
                }
            }
            if (has_bg_run) {
                smacs_vt_bg_push(rc, px + (double)run_start_c * cw,
                                 (double)(cols - run_start_c) * cw + 0.5,
                                 run_bg_r, run_bg_g, run_bg_b);
            }

            /* 2. Build attributed string & CoreText layout only if row has visible glyphs */
            if (has_visible_glyph) {
                uiAttributedString *as = uiNewAttributedString("");
                int nruns = 0;
                size_t byte_pos = 0;

                for (int c = 0; c < cols; c++) {
                    const SmacsCellSnap *cs = &row_snap[c];
                    if (cs->attr & 0x80) continue; /* SMACS_VT_ATTR_CONT */

                    double fr, fg_c, fb, br, bg_c, bb;
                    decode_vt_color(cs->fg, 1, th, &fr, &fg_c, &fb);
                    decode_vt_color(cs->bg, 0, th, &br, &bg_c, &bb);
                    if (cs->attr & 0x10) {
                        double tr = fr, tg = fg_c, tb = fb;
                        fr = br; fg_c = bg_c; fb = bb;
                        br = tr; bg_c = tg; bb = tb;
                    }
                    if (c == block_cur_c) {
                        fr = th->bg[0];
                        fg_c = th->bg[1];
                        fb = th->bg[2];
                    }
                    double alpha = (cs->attr & 0x02) ? 0.55 : 1.0; /* SMACS_VT_ATTR_DIM */
                    uint8_t s_attr = cs->attr & (0x01 | 0x04 | 0x08); /* bold | italic | underline */

                    const char *glyph = cs->bytes;
                    size_t glen = strlen(glyph);
                    if (glen == 0) { glyph = " "; glen = 1; }
                    uiAttributedStringAppendUnattributed(as, glyph);

                    if (nruns > 0) {
                        SmacsStyleRun *prev = &runs[nruns - 1];
                        if (prev->r == fr && prev->g == fg_c && prev->b == fb &&
                            prev->a == alpha && prev->attr == s_attr) {
                            prev->len += glen;
                            byte_pos += glen;
                            continue;
                        }
                    }
                    SmacsStyleRun *nr = &runs[nruns++];
                    nr->start = byte_pos;
                    nr->len = glen;
                    nr->r = fr; nr->g = fg_c; nr->b = fb; nr->a = alpha;
                    nr->attr = s_attr;
                    byte_pos += glen;
                }

                for (int ri = 0; ri < nruns; ri++) {
                    SmacsStyleRun *sr = &runs[ri];
                    size_t s0 = sr->start;
                    size_t s1 = sr->start + sr->len;
                    uiAttributedStringSetAttribute(as, uiNewColorAttribute(sr->r, sr->g, sr->b, sr->a), s0, s1);
                    if (sr->attr & 0x01) {
                        uiAttributedStringSetAttribute(as, uiNewWeightAttribute(uiTextWeightBold), s0, s1);
                    }
                    if (sr->attr & 0x04) {
                        uiAttributedStringSetAttribute(as, uiNewItalicAttribute(uiTextItalicItalic), s0, s1);
                    }
                    if (sr->attr & 0x08) {
                        uiAttributedStringSetAttribute(as, uiNewUnderlineAttribute(uiUnderlineSingle), s0, s1);
                    }
                }

                uiDrawTextLayoutParams params;
                params.String = as;
                params.DefaultFont = &custom;
                params.Width = 100000.0;
                params.Align = uiDrawTextAlignLeft;
                rc->tl = uiDrawNewTextLayout(&params);
                uiFreeAttributedString(as);
            }
            rc->valid = (rc->snap != NULL);
        }

        for (int bi = 0; bi < rc->bg_count; bi++) {
            const SmacsBgRun *br = &rc->bg_runs[bi];
            fill_solid_rect(ctx, br->x, ry, br->w, ch + 0.5, br->r, br->g, br->b, 1.0);
        }
        if (rc->tl) {
            uiDrawText(ctx, rc->tl, px, ry);
        }
    }

    /* 3. Draw vertical Bar cursor when cursor_style == 0 */
    if (show_cursor && cursor_style == 0 && cur_r >= 0 && cur_r < rows && cur_c >= 0 && cur_c < cols) {
        double cx = px + (double)cur_c * cw;
        double cy = py + (double)cur_r * ch;
        fill_solid_rect(ctx, cx, cy + 1.0, 2.2, ch - 2.0,
                        th->cursor[0], th->cursor[1], th->cursor[2], 1.0);
    }

    /* 4. Draw vertical scrollbar in rightmost 14px when document exceeds viewport */
    if (g_sb_total > g_sb_vis && area_w > 60.0 && area_h > 20.0) {
        double sb_x = area_w - 13.0;
        double track_y = 4.0;
        double track_h = area_h - 8.0;
        fill_solid_rect(ctx, sb_x, track_y, 10.0, track_h,
                        th->fg[0], th->fg[1], th->fg[2], 0.08);
        int max_sy = g_sb_total - g_sb_vis;
        double thumb_h = track_h * ((double)g_sb_vis / (double)g_sb_total);
        if (thumb_h < 28.0) thumb_h = 28.0;
        if (thumb_h > track_h) thumb_h = track_h;
        double frac = (max_sy > 0) ? ((double)g_sb_sy / (double)max_sy) : 0.0;
        if (frac < 0.0) frac = 0.0;
        if (frac > 1.0) frac = 1.0;
        double thumb_y = track_y + frac * (track_h - thumb_h);
        fill_solid_rect(ctx, sb_x + 1.5, thumb_y, 7.0, thumb_h,
                        th->fg[0], th->fg[1], th->fg[2], 0.34);
    }

    free(row_snap);
    free(runs);
}

/* -------------------------------------------------------------------------
 * Native Floating Cocoa Completion Popup (NSPanel + NSTableView)
 * ------------------------------------------------------------------------- */

@interface SmacsCompPanel : NSPanel
@end

@implementation SmacsCompPanel
- (BOOL)canBecomeKeyWindow { return NO; }
- (BOOL)canBecomeMainWindow { return NO; }
@end

@interface SmacsCompTableView : NSTableView
@end

@implementation SmacsCompTableView
- (BOOL)acceptsFirstMouse:(NSEvent *)event {
    (void)event;
    return YES;
}
@end

@interface SmacsCompRowView : NSTableRowView
@property (nonatomic, assign) double accR;
@property (nonatomic, assign) double accG;
@property (nonatomic, assign) double accB;
@end

@implementation SmacsCompRowView
- (void)drawSelectionInRect:(NSRect)dirtyRect {
    (void)dirtyRect;
    if ([self isSelected]) {
        NSRect r = NSInsetRect([self bounds], 4.0, 1.0);
        NSBezierPath *bp = [NSBezierPath bezierPathWithRoundedRect:r xRadius:5.0 yRadius:5.0];
        [[NSColor colorWithCalibratedRed:self.accR green:self.accG blue:self.accB alpha:0.90] setFill];
        [bp fill];
    }
}
@end

static volatile int g_comp_accept_idx = -1;

@interface SmacsCompController : NSObject <NSTableViewDataSource, NSTableViewDelegate> {
@public
    SmacsCompPanel *panel;
    NSView *container;
    NSScrollView *scrollView;
    SmacsCompTableView *tableView;
    NSTableColumn *colWord;
    NSTableColumn *colKind;
    NSTextField *footerLbl;
    NSMutableArray *words;
    NSMutableArray *kinds;
    int selectedIdx;
    int totalCount;
    int resolvedTheme;
    double fontSize;
    NSString *fontFamily;
    NSString *prefixStr;
}
- (void)rowClicked:(id)sender;
@end

@implementation SmacsCompController

- (instancetype)init {
    self = [super init];
    if (self) {
        words = [[NSMutableArray alloc] init];
        kinds = [[NSMutableArray alloc] init];
        fontFamily = [@"Menlo" retain];
        prefixStr = [@"" retain];
        fontSize = 14.0;
        resolvedTheme = 0;
        selectedIdx = 0;
        totalCount = 0;
    }
    return self;
}

- (void)dealloc {
    [words release];
    [kinds release];
    [fontFamily release];
    [prefixStr release];
    if (tableView) {
        [tableView setDataSource:nil];
        [tableView setDelegate:nil];
        [tableView release];
    }
    [scrollView release];
    [footerLbl release];
    [container release];
    [panel release];
    [super dealloc];
}

- (NSInteger)numberOfRowsInTableView:(NSTableView *)tv {
    (void)tv;
    return (NSInteger)[words count];
}

- (NSTableRowView *)tableView:(NSTableView *)tv rowViewForRow:(NSInteger)row {
    (void)tv; (void)row;
    const SmacsTheme *th = &g_themes[resolvedTheme];
    SmacsCompRowView *rv = [[[SmacsCompRowView alloc] initWithFrame:NSZeroRect] autorelease];
    int is_light = (resolvedTheme == 1 || resolvedTheme == 3);
    if (is_light) {
        rv.accR = th->cursor[0]; rv.accG = th->cursor[1]; rv.accB = th->cursor[2];
    } else {
        rv.accR = th->cursor[0] * 0.55; rv.accG = th->cursor[1] * 0.55; rv.accB = th->cursor[2] * 0.55;
    }
    [rv setSelectionHighlightStyle:NSTableViewSelectionHighlightStyleRegular];
    return rv;
}

- (NSColor *)kindColorFor:(NSString *)k isLight:(int)isLight {
    if ([k isEqualToString:@"kw"] || [k isEqualToString:@"ctrl"]) {
        return isLight ? [NSColor colorWithCalibratedRed:0.55 green:0.20 blue:0.68 alpha:1.0]
                       : [NSColor colorWithCalibratedRed:0.78 green:0.58 blue:0.98 alpha:1.0];
    }
    if ([k isEqualToString:@"type"]) {
        return isLight ? [NSColor colorWithCalibratedRed:0.62 green:0.40 blue:0.02 alpha:1.0]
                       : [NSColor colorWithCalibratedRed:0.96 green:0.78 blue:0.38 alpha:1.0];
    }
    if ([k isEqualToString:@"fn"] || [k isEqualToString:@"meth"] || [k isEqualToString:@"builtin"] || [k isEqualToString:@"core"]) {
        return isLight ? [NSColor colorWithCalibratedRed:0.06 green:0.40 blue:0.78 alpha:1.0]
                       : [NSColor colorWithCalibratedRed:0.42 green:0.72 blue:0.98 alpha:1.0];
    }
    if ([k isEqualToString:@"var"] || [k isEqualToString:@"decl"]) {
        return isLight ? [NSColor colorWithCalibratedRed:0.10 green:0.52 blue:0.28 alpha:1.0]
                       : [NSColor colorWithCalibratedRed:0.36 green:0.86 blue:0.62 alpha:1.0];
    }
    return isLight ? [NSColor colorWithCalibratedWhite:0.45 alpha:1.0]
                   : [NSColor colorWithCalibratedWhite:0.62 alpha:1.0];
}

- (NSView *)tableView:(NSTableView *)tv viewForTableColumn:(NSTableColumn *)tableColumn row:(NSInteger)row {
    if (row < 0 || row >= (NSInteger)[words count]) return nil;
    NSString *ident = [tableColumn identifier];
    BOOL isSelected = (row == (NSInteger)selectedIdx);
    const SmacsTheme *th = &g_themes[resolvedTheme];
    int is_light = (resolvedTheme == 1 || resolvedTheme == 3);

    NSView *cell = [tv makeViewWithIdentifier:ident owner:self];
    NSTextField *tf = nil;
    if (!cell) {
        CGFloat cw = [tableColumn width];
        cell = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, cw, 24.0)] autorelease];
        [cell setIdentifier:ident];
        tf = [[[NSTextField alloc] initWithFrame:NSMakeRect(6.0, 3.0, cw - 12.0, 18.0)] autorelease];
        [tf setBezeled:NO];
        [tf setDrawsBackground:NO];
        [tf setEditable:NO];
        [tf setSelectable:NO];
        [[tf cell] setLineBreakMode:NSLineBreakByTruncatingTail];
        [[tf cell] setUsesSingleLineMode:YES];
        [tf setAutoresizingMask:NSViewWidthSizable | NSViewMinYMargin | NSViewMaxYMargin];
        [tf setTag:101];
        [cell addSubview:tf];
    } else {
        tf = (NSTextField *)[cell viewWithTag:101];
    }

    if ([ident isEqualToString:@"word"]) {
        NSString *w = [words objectAtIndex:(NSUInteger)row];
        CGFloat fsz = (fontSize >= 10.0 && fontSize <= 20.0) ? (CGFloat)fontSize : 13.0;
        if (fsz > 14.5) fsz = 14.0;
        NSFont *f = fontFamily ? [NSFont fontWithName:fontFamily size:fsz] : nil;
        if (!f) f = [NSFont userFixedPitchFontOfSize:fsz];
        NSColor *fgCol = isSelected
            ? [NSColor whiteColor]
            : [NSColor colorWithCalibratedRed:th->fg[0] green:th->fg[1] blue:th->fg[2] alpha:1.0];

        NSMutableAttributedString *attr = [[[NSMutableAttributedString alloc] initWithString:w attributes:@{
            NSFontAttributeName: f,
            NSForegroundColorAttributeName: fgCol
        }] autorelease];
        if (!isSelected && prefixStr && [prefixStr length] > 0) {
            NSRange r = [w rangeOfString:prefixStr options:(NSCaseInsensitiveSearch | NSAnchoredSearch)];
            if (r.location != NSNotFound && r.length > 0) {
                NSFont *bf = [[NSFontManager sharedFontManager] convertFont:f toHaveTrait:NSBoldFontMask];
                [attr addAttributes:@{
                    NSFontAttributeName: (bf ? bf : f),
                    NSForegroundColorAttributeName: [NSColor colorWithCalibratedRed:th->cursor[0] green:th->cursor[1] blue:th->cursor[2] alpha:1.0]
                } range:r];
            }
        }
        [tf setAttributedStringValue:attr];
    } else {
        NSString *k = [kinds objectAtIndex:(NSUInteger)row];
        NSString *badge = ([k length] > 0) ? [NSString stringWithFormat:@"[%@]", k] : @"";
        [tf setAlignment:NSTextAlignmentRight];
        [tf setFont:[NSFont systemFontOfSize:11.0 weight:NSFontWeightMedium]];
        [tf setTextColor:(isSelected ? [NSColor colorWithCalibratedWhite:0.95 alpha:0.92]
                                     : [self kindColorFor:k isLight:is_light])];
        [tf setStringValue:badge];
    }
    return cell;
}

- (void)rowClicked:(id)sender {
    (void)sender;
    if (!tableView) return;
    NSInteger cr = [tableView clickedRow];
    if (cr >= 0 && cr < (NSInteger)[words count]) {
        g_comp_accept_idx = (int)cr;
    }
}

@end

static SmacsCompController *g_comp_ctrl = nil;

static void ensure_comp_panel(void) {
    if (g_comp_ctrl) return;
    g_comp_ctrl = [[SmacsCompController alloc] init];

    NSRect r = NSMakeRect(0.0, 0.0, 280.0, 200.0);
    SmacsCompPanel *p = [[SmacsCompPanel alloc]
        initWithContentRect:r
                  styleMask:(NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel)
                    backing:NSBackingStoreBuffered
                      defer:NO];
    [p setFloatingPanel:YES];
    [p setBecomesKeyOnlyIfNeeded:YES];
    [p setHidesOnDeactivate:YES];
    [p setHasShadow:YES];
    [p setOpaque:NO];
    [p setBackgroundColor:[NSColor clearColor]];
    [p setLevel:NSFloatingWindowLevel];

    NSView *cont = [[NSView alloc] initWithFrame:NSMakeRect(0.0, 0.0, 280.0, 200.0)];
    [cont setWantsLayer:YES];
    [[cont layer] setCornerRadius:8.0];
    [[cont layer] setBorderWidth:1.0];
    [[cont layer] setMasksToBounds:YES];
    [cont setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];

    NSScrollView *sv = [[NSScrollView alloc] initWithFrame:NSMakeRect(0.0, 22.0, 280.0, 178.0)];
    [sv setHasVerticalScroller:YES];
    [sv setAutohidesScrollers:YES];
    [sv setDrawsBackground:NO];
    [sv setBorderType:NSNoBorder];
    [sv setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];

    SmacsCompTableView *tv = [[SmacsCompTableView alloc] initWithFrame:NSMakeRect(0.0, 0.0, 280.0, 178.0)];
    [tv setHeaderView:nil];
    [tv setRowHeight:24.0];
    [tv setIntercellSpacing:NSMakeSize(0.0, 0.0)];
    [tv setBackgroundColor:[NSColor clearColor]];
    [tv setAllowsMultipleSelection:NO];
    [tv setAllowsEmptySelection:YES];
    [tv setFocusRingType:NSFocusRingTypeNone];

    NSTableColumn *cw = [[[NSTableColumn alloc] initWithIdentifier:@"word"] autorelease];
    [cw setWidth:200.0];
    [cw setResizingMask:NSTableColumnAutoresizingMask];
    [tv addTableColumn:cw];

    NSTableColumn *ck = [[[NSTableColumn alloc] initWithIdentifier:@"kind"] autorelease];
    [ck setWidth:64.0];
    [ck setMinWidth:56.0];
    [ck setMaxWidth:80.0];
    [tv addTableColumn:ck];

    [tv setDataSource:g_comp_ctrl];
    [tv setDelegate:g_comp_ctrl];
    [tv setTarget:g_comp_ctrl];
    [tv setAction:@selector(rowClicked:)];
    [tv setDoubleAction:@selector(rowClicked:)];
    [sv setDocumentView:tv];

    NSTextField *fl = [[NSTextField alloc] initWithFrame:NSMakeRect(8.0, 2.0, 264.0, 18.0)];
    [fl setBezeled:NO];
    [fl setDrawsBackground:NO];
    [fl setEditable:NO];
    [fl setSelectable:NO];
    [fl setFont:[NSFont systemFontOfSize:10.5]];
    [fl setAutoresizingMask:NSViewWidthSizable | NSViewMaxYMargin];

    [cont addSubview:sv];
    [cont addSubview:fl];
    [p setContentView:cont];

    g_comp_ctrl->panel = p;
    g_comp_ctrl->container = cont;
    g_comp_ctrl->scrollView = sv;
    g_comp_ctrl->tableView = tv;
    g_comp_ctrl->colWord = cw;
    g_comp_ctrl->colKind = ck;
    g_comp_ctrl->footerLbl = fl;
}

void smacs_mac_comp_update(int cursor_row, int anchor_col, int selected_idx, int total_count,
                           const char *prefix, const char *items_tsv,
                           const char *font_family, double font_size, int theme_id) {
    @autoreleasepool {
        if (!g_main_win || !g_area_view) return;
        ensure_comp_panel();

        int tid = resolve_theme_id(theme_id);
        const SmacsTheme *th = &g_themes[tid];
        int is_light = (tid == 1 || tid == 3);

        [g_comp_ctrl->words removeAllObjects];
        [g_comp_ctrl->kinds removeAllObjects];

        int maxWordChars = 12;
        if (items_tsv && *items_tsv) {
            NSString *raw = [NSString stringWithUTF8String:items_tsv];
            NSArray *parts = [raw componentsSeparatedByString:@"\t"];
            for (NSString *it in parts) {
                if ([it length] == 0) continue;
                NSRange sep = [it rangeOfString:@"|" options:NSBackwardsSearch];
                NSString *w = (sep.location != NSNotFound) ? [it substringToIndex:sep.location] : it;
                NSString *k = (sep.location != NSNotFound) ? [it substringFromIndex:sep.location + 1] : @"";
                if ((int)[w length] > maxWordChars) maxWordChars = (int)[w length];
                [g_comp_ctrl->words addObject:w];
                [g_comp_ctrl->kinds addObject:k];
            }
        }

        int nitems = (int)[g_comp_ctrl->words count];
        if (nitems <= 0) {
            if ([g_comp_ctrl->panel parentWindow]) {
                [g_main_win removeChildWindow:g_comp_ctrl->panel];
            }
            [g_comp_ctrl->panel orderOut:nil];
            return;
        }

        if (selected_idx < 0) selected_idx = 0;
        if (selected_idx >= nitems) selected_idx = nitems - 1;
        g_comp_ctrl->selectedIdx = selected_idx;
        g_comp_ctrl->totalCount = (total_count > nitems) ? total_count : nitems;
        g_comp_ctrl->resolvedTheme = tid;
        g_comp_ctrl->fontSize = font_size;

        [g_comp_ctrl->fontFamily release];
        g_comp_ctrl->fontFamily = [(font_family && *font_family) ? [NSString stringWithUTF8String:font_family] : @"Menlo" retain];
        [g_comp_ctrl->prefixStr release];
        g_comp_ctrl->prefixStr = [(prefix ? [NSString stringWithUTF8String:prefix] : @"") retain];

        /* Theme container styling */
        double bgOff = is_light ? -0.025 : 0.045;
        double br = th->bg[0] + bgOff, bg = th->bg[1] + bgOff, bb = th->bg[2] + bgOff;
        if (br < 0.0) br = 0.0; if (br > 1.0) br = 1.0;
        if (bg < 0.0) bg = 0.0; if (bg > 1.0) bg = 1.0;
        if (bb < 0.0) bb = 0.0; if (bb > 1.0) bb = 1.0;
        NSColor *bgCol = [NSColor colorWithCalibratedRed:br green:bg blue:bb alpha:0.98];
        NSColor *bdCol = [NSColor colorWithCalibratedRed:th->fg[0] green:th->fg[1] blue:th->fg[2] alpha:0.22];
        [[g_comp_ctrl->container layer] setBackgroundColor:[bgCol CGColor]];
        [[g_comp_ctrl->container layer] setBorderColor:[bdCol CGColor]];
        [g_comp_ctrl->footerLbl setTextColor:[NSColor colorWithCalibratedRed:th->fg[0] green:th->fg[1] blue:th->fg[2] alpha:0.65]];
        [g_comp_ctrl->footerLbl setStringValue:[NSString stringWithFormat:@"%d / %d   ↑↓ select · Tab/↵ accept · Esc", selected_idx + 1, g_comp_ctrl->totalCount]];

        /* Size panel cleanly */
        double charW = (g_cell_w > 4.0) ? g_cell_w : 8.4;
        double popW = (double)maxWordChars * charW + 104.0;
        if (popW < 250.0) popW = 250.0;
        if (popW > 460.0) popW = 460.0;
        int visRows = (nitems < 8) ? nitems : 8;
        double listH = (double)visRows * 24.0;
        double popH = listH + 24.0;

        [g_comp_ctrl->colWord setWidth:(CGFloat)(popW - 76.0)];
        [g_comp_ctrl->colKind setWidth:64.0];
        [g_comp_ctrl->scrollView setFrame:NSMakeRect(0.0, 22.0, popW, listH + 2.0)];
        [g_comp_ctrl->footerLbl setFrame:NSMakeRect(8.0, 2.0, popW - 16.0, 18.0)];

        /* Compute screen coordinates relative to cursor position in g_area_view */
        double cw = (g_cell_w > 1.0) ? g_cell_w : 8.4;
        double ch = (g_cell_h > 1.0) ? g_cell_h : 17.0;
        if (cursor_row < 1) cursor_row = 1;
        if (anchor_col < 1) anchor_col = 1;
        double vx = g_pad_x + (double)(anchor_col - 1) * cw - 4.0;
        double vyTop = g_pad_y + (double)(cursor_row - 1) * ch;
        double vyBot = g_pad_y + (double)cursor_row * ch;
        CGFloat areaH = [g_area_view bounds].size.height;
        NSPoint ptBelow = [g_area_view isFlipped]
            ? NSMakePoint(vx, vyBot + 2.0)
            : NSMakePoint(vx, areaH - (vyBot + 2.0));
        NSPoint ptAbove = [g_area_view isFlipped]
            ? NSMakePoint(vx, vyTop - 2.0)
            : NSMakePoint(vx, areaH - (vyTop - 2.0));

        NSPoint winBelow = [g_area_view convertPoint:ptBelow toView:nil];
        NSPoint winAbove = [g_area_view convertPoint:ptAbove toView:nil];
        NSPoint scrBelow = [g_main_win convertPointToScreen:winBelow];
        NSPoint scrAbove = [g_main_win convertPointToScreen:winAbove];

        NSScreen *scr = [g_main_win screen];
        if (!scr) scr = [NSScreen mainScreen];
        NSRect visFrame = scr ? [scr visibleFrame] : NSMakeRect(0.0, 0.0, 1440.0, 900.0);

        double ox = scrBelow.x;
        double oy = scrBelow.y - popH;
        if (oy < visFrame.origin.y + 4.0) {
            oy = scrAbove.y;
        }
        if (ox + popW > NSMaxX(visFrame) - 4.0) ox = NSMaxX(visFrame) - popW - 4.0;
        if (ox < visFrame.origin.x + 4.0) ox = visFrame.origin.x + 4.0;
        if (oy + popH > NSMaxY(visFrame) - 4.0) oy = NSMaxY(visFrame) - popH - 4.0;
        if (oy < visFrame.origin.y + 4.0) oy = visFrame.origin.y + 4.0;

        [g_comp_ctrl->panel setFrame:NSMakeRect(ox, oy, popW, popH) display:YES];
        [g_comp_ctrl->tableView reloadData];
        [g_comp_ctrl->tableView selectRowIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)selected_idx]
                            byExtendingSelection:NO];
        [g_comp_ctrl->tableView scrollRowToVisible:(NSInteger)selected_idx];

        if (![g_comp_ctrl->panel parentWindow]) {
            [g_main_win addChildWindow:g_comp_ctrl->panel ordered:NSWindowAbove];
        }
        [g_comp_ctrl->panel orderFront:nil];
    }
}

void smacs_mac_comp_hide(void) {
    @autoreleasepool {
        if (!g_comp_ctrl || !g_comp_ctrl->panel) return;
        NSWindow *pw = [g_comp_ctrl->panel parentWindow];
        if (pw) {
            [pw removeChildWindow:g_comp_ctrl->panel];
        }
        [g_comp_ctrl->panel orderOut:nil];
    }
}

int smacs_mac_comp_pop_accept(void) {
    int v = g_comp_accept_idx;
    g_comp_accept_idx = -1;
    return v;
}

void smacs_mac_comp_cleanup(void) {
    @autoreleasepool {
        smacs_mac_comp_hide();
        if (g_comp_ctrl) {
            [g_comp_ctrl release];
            g_comp_ctrl = nil;
        }
        g_comp_accept_idx = -1;
    }
}
