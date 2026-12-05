#import "LyricsPiPText.h"
#import "Shared/Lyrics/KaraokeTiming.h"

SGLyricsPiPTextKind SGLyricsPiPTextFor(NSArray<SGKaraokeLine *> *lines, NSInteger positionMs,
                                       NSString **current, NSString **next, SGKaraokeLine **selected,
                                       NSInteger *nextBoundaryMs) {
    SGLyricsPiPTextKind kind = SGLyricsPiPTextNoLyrics;
    SGKaraokeLine *source = nil;
    NSInteger boundary = NSIntegerMax;
    NSString *shown = @"", *following = @"";
    if (lines && !lines.count) {
        kind = SGLyricsPiPTextInstrumental;
    } else if (lines.count) {
        BOOL timed = SGKaraokePublishedTiming(lines) != SGKaraokeTimingNone;
        if (timed && !lines.lastObject.start) {
            timed = NO;
            for (SGKaraokeLine *line in lines) if (line.end > 0 || line.start > 0) { timed = YES; break; }
        }
        if (!timed) {
            kind = SGLyricsPiPTextUntimed;
            source = lines.firstObject;
            shown = SGKaraokeLineText(lines.firstObject);
        } else {
            NSInteger index = SGKaraokeLeadLine(lines, positionMs);
            SGKaraokeLine *line = index >= 0 ? lines[index] : nil;
            // LeadLine keeps the last line between verses and after the song's final lyric. Only a word-timed
            // line's end is the source's; a line-timed one's is an estimate (KaraokeTiming.m timedLine) that
            // can run out mid-note, and its breaks come as their own empty or ♪ lines.
            NSInteger end = MAX(line.end, line.words.lastObject.end);
            BOOL over = line.timing == SGKaraokeTimingWords && positionMs > end;
            NSString *text = line && !over ? SGKaraokeLineText(line) : @"♪";
            if (index + 1 < (NSInteger)lines.count) {
                SGKaraokeLine *nextLine = lines[index + 1];
                following = SGKaraokeLineText(nextLine);
                boundary = line ? MAX(nextLine.start, SGKaraokeSungEnd(line)) : nextLine.start;
            }
            if (!text.length || [text isEqualToString:@"♪"]) {
                kind = SGLyricsPiPTextInstrumental;
            } else {
                kind = SGLyricsPiPTextLine;
                shown = text;
                source = line;
                if (line.timing == SGKaraokeTimingWords && end < NSIntegerMax) boundary = MIN(boundary, end + 1);
            }
        }
    }
    if (current) *current = shown ?: @"";
    if (next) *next = following ?: @"";
    if (selected) *selected = source;
    if (nextBoundaryMs) *nextBoundaryMs = boundary;
    return kind;
}
