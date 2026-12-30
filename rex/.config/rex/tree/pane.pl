#!/usr/bin/perl
# What runs in the pane of a tree, and of a project panel: pane.pl left|right, the side of the tab it is on. It shows what the plugin writes to it (pane.lua) and reports what the mouse does.
# Rex keeps the click that gives a pane focus to itself: the pane is told of the focus alone, and finds out about the click.
use strict;
use warnings;
use POSIX ();
use Time::HiRes ();

my %BUTTON = (0 => 'press', 2 => 'menu', 64 => 'up', 65 => 'down');
my ($DRAGGED, $POINTER_MOVED) = (32, 35);
my $IS_ON_THE_RIGHT = ($ARGV[0] || '') eq 'right';
my ($FOLDER) = $0 =~ m{^(.*)/};
# The pointer's place as Rex last told it, { x, y, at }. It is not told while another app is in front, so an older one may
# be wrong; macOS knows the place then (pointer.js).
my $pointer;
my $FRESH_FOR = 1;
# A focus this long after the mouse was pressed came of something else, such as a key.
my $CLICKED_WITHIN = 0.7;
# The tree has no keys: it hands the focus on when the mouse leaves it, or rests in it this long.
my $RESTS_FOR = 3;
# The lines the plugin sent (draw.lua): { y => { row, is_lit, indent, mark, text, buttons => [{ from, to, text }] } }; and as
# printed. A button without text is on the row's mark.
my (%lines, %printed);
# The size they were printed at.
my $printed_at = '';
# A mouse that left the pane upwards or downwards tells nothing of it, so after this long at rest its row is let go.
my $LIT_FOR = 5;
# How far a card reaches into an empty line beside its own and into one with text, how far before its text, and how near
# the pane's edge, in points.
my ($INTO_EMPTY, $INTO_TEXT, $BEFORE, $TO_EDGE) = (6, 2, 10, 6);
my $MARK_CELLS = 3;
# An icon starts with its cell and is wider, so its middle is this much of a cell further right.
my $ICON_OFF_CENTRE = 0.25;
my $points;
# What the pane says of what the mouse rests on (draw.lua): { y, from, to, lines => [ added to the first line, to the second ] }.
my @tips;
# The one under the mouse, since when, and whether it shows yet.
my ($tip, $tip_at, $tip_shows);
my $TIP_AFTER = 0.6;
my $has_focus;
my $moved_at;
my $input = '';
# macOS telling of the press that gave focus, until the mouse is let go (pointer.js): { from, told => the pointer as Rex told it
# before, is_heard => whether that press was one, input => what is not whole yet }.
my $followed;
# The name of the chat being dragged, { width, text }, which goes along with the mouse; and how far its card reaches above and below its line, in points.
my $carried;
my $AROUND_LABEL = 3;

require "$FOLDER/cards.pl";
come_to_front();
system('stty', 'raw', '-echo') == 0 or die "tree: no terminal\n";
$| = 1;
# The title the tab wears while the tree has the focus, until the plugin tells that of the chat beside it. The alternate screen: a tree made smaller would leave its old
# lines above the new ones.
print "\e]0;" . ($IS_ON_THE_RIGHT ? 'Project' : 'Projects') . "\a\e[?1049h\e[?1003h\e[?1006h\e[?1004h\e[?25l\e[?7l\e[2J";
report('ready', 1, 0);
while (1) {
  if ($tip && !$tip_shows && !heard_before($tip_at + $TIP_AFTER)) { $tip_shows = 1; paint(); next }
  if ($has_focus && !$followed && !heard_before($moved_at + $RESTS_FOR)) { hand_on_focus(); next }
  if ($points && !$has_focus && !heard_before($pointer->{at} + $LIT_FOR)) { $points = 0; paint(); next }
  my ($typed, $pointed) = what_was_heard();
  follow_on() if $pointed;
  next if !$typed;
  sysread(STDIN, $input, 65536, length $input) or last;
  take_all();
}

sub now { return Time::HiRes::time() }

sub heard_before {
  my ($time) = @_;
  my $seconds = $time - now();
  return 0 if $seconds <= 0;
  return select(my $waiting = all_heard(), undef, undef, $seconds);
}

sub all_heard {
  my $all = '';
  vec($all, fileno($_), 1) = 1 for \*STDIN, $followed ? $followed->{from} : ();
  return $all;
}

# Waits for either: the pane's own input, and macOS on the mouse.
sub what_was_heard {
  select(my $heard = all_heard(), undef, undef, undef);
  return (vec($heard, fileno(STDIN), 1), $followed && vec($heard, fileno($followed->{from}), 1));
}

# A Mac may start this through login, which Rex would name as what runs here; the plugin looks for this script.
sub come_to_front {
  local $SIG{TTOU} = 'IGNORE';
  setpgrp(0, 0);
  POSIX::tcsetpgrp(0, $$);
}

# The plugin hears a status record, and takes it away again so that the next one like it is news.
# $ago: how many milliseconds ago the mouse was pressed.
sub report {
  my ($what, $x, $y, $ago) = @_;
  my $id = "tree-pane/$what/$x/$y/" . ($ago || 0);
  print "\e]7501;state=idle:id=$id\e\\\e]7501;state=clear:id=$id\e\\";
}

sub take_all {
  while (length $input) {
    if ($input =~ s/^\e_(.*?)\e\\//s) { from_plugin($1) }
    elsif ($input =~ s/^\e\[<(\d+);(\d+);(\d+)([Mm])//) { mouse($1, $2, $3, $4 eq 'm') }
    elsif ($input =~ s/^\e\[I//) { gained_focus() }
    elsif ($input =~ s/^\e\[O//) { undef $has_focus }
    elsif ($input =~ /^\e(_.*|\[(<[\d;]*)?)?$/s) { return }    # the rest is on its way
    else { $input = ''; hand_on_focus() }                      # a key
  }
}

sub from_plugin {
  my ($text) = @_;
  return report('ready', 1, 0) if $text eq '?';
  if ($text =~ s/^tips//) { take_tips(substr $text, 1); return paint() }
  if ($text =~ s/^carry //) { take_carried($text); return paint() }
  if ($text =~ s/^title //) { print "\e]0;$text\a"; return }
  for (split /\x1e/, $text) {
    my ($y, $row, $is_lit, $indent, $mark, $text, @buttons) = split /\x1f/, $_, -1;
    $lines{$y} = { row => $row, is_lit => $is_lit, indent => $indent, mark => $mark, text => $text, buttons => [] };
    while (my ($from, $to, $button) = splice @buttons, 0, 3) { push @{ $lines{$y}{buttons} }, { from => $from, to => $to, text => $button } }
  }
  paint();
}

sub take_tips {
  my ($text) = @_;
  @tips = map { my ($y, $from, $to, @lines) = split /\x1f/, $_, -1; { y => $y, from => $from, to => $to, lines => \@lines } } split /\x1e/, $text;
}

sub take_carried {
  my ($width, $text) = split /\x1f/, $_[0];
  $carried = $width ? { width => $width, text => $text } : undef;
}

# Beside the mouse and clear of it, so that what is under it still lights: { y, from, to }. It has no place once the mouse left the pane.
sub place_of_label {
  return if !$carried || !$points;
  my ($rows, $columns) = window_size();
  my ($y, $from) = ($pointer->{y} < $rows ? $pointer->{y} + 1 : $rows - 1, $pointer->{x} + 2);
  my $last = $columns - $carried->{width} - 1;
  $from = $last if $from > $last;
  return { y => $y, from => $from, to => $from + $carried->{width} - 1 };
}

# The time starts anew when the mouse comes to another.
sub find_tip {
  my ($under) = $points ? grep { $pointer->{y} == $_->{y} && $pointer->{x} >= $_->{from} && $pointer->{x} <= $_->{to} } @tips : ();
  my $is_same = $tip && $under && $tip->{y} == $under->{y} && "@{ $tip->{lines} }" eq "@{ $under->{lines} }";
  ($tip_at, $tip_shows) = (now(), 0) if !$is_same;
  $tip = $under;
}

# The row under the mouse is lit, and more so the button. Done here, as the plugin would answer late.
sub paint {
  forget_moved_lines();
  find_tip();
  my $line = $points && $lines{ $pointer->{y} };
  my ($button) = $line ? grep { $pointer->{x} >= $_->{from} && $pointer->{x} <= $_->{to} } @{ $line->{buttons} } : ();
  my $is_clicked = $button || $line && $line->{row} ne '';
  my $all = changed_cards($line, $button) . changed_lines($button);
  # In one go (2026), so that no card shows without its text.
  print "\e[?2026h$all\e]22;" . ($is_clicked ? 'pointer' : 'default') . "\e\\\e[?2026l" if $all ne '';
}

sub changed_lines {
  my ($button) = @_;
  my $label = place_of_label();
  my $changed = '';
  for my $y (sort { $a <=> $b } keys %lines) {
    my $wanted = $lines{$y}{text} . ($button && $y == $pointer->{y} ? $button->{text} : '');
    $wanted .= $tip->{lines}[$y - 1] if $tip_shows && $y <= 2;
    $wanted .= "\e[$label->{from}G$carried->{text}" if $label && $y == $label->{y};
    next if defined $printed{$y} && $printed{$y} eq $wanted;
    $printed{$y} = $wanted;
    $changed .= "\e[$y;1H$wanted";
  }
  return $changed;
}

sub changed_cards {
  my ($line, $button) = @_;
  my ($rows, $columns, $width, $height) = window_size();
  return '' if !$width;
  my ($cell_width, $cell_height) = ($width / $columns, $height / $rows);
  my %is_lit = map { $_->{row} => 1 } grep { $_->{is_lit} } values %lines;
  my @cards = map { row_card('selected', $_, $cell_width, $cell_height, $width) } keys %is_lit;
  push @cards, row_card('hovered', $line->{row}, $cell_width, $cell_height, $width) if $line && $line->{row} ne '';
  push @cards, button_card($line, $button, $cell_width, $cell_height) if $button;
  push @cards, map { mark_card("mark:$lines{$_}{mark}", $_, $cell_width, $cell_height) } grep { $lines{$_}{mark} ne '' } keys %lines;
  push @cards, label_cards($cell_width, $cell_height);
  return show_cards($cell_width, $cell_height, $columns, $rows, @cards);
}

sub row_card {
  my ($kind, $row, $cell_width, $cell_height, $width) = @_;
  my ($first, $last) = (sort { $a <=> $b } grep { $lines{$_}{row} eq $row } keys %lines)[0, -1];
  my ($top, $bottom) = (($first - 1) * $cell_height - reach_into($first - 1), $last * $cell_height + reach_into($last + 1));
  return [$kind, $lines{$first}{indent} * $cell_width - $BEFORE, $top, $width - $TO_EDGE, $bottom];
}

# An empty line has at most the line down from a project.
sub reach_into {
  my ($y) = @_;
  return $INTO_TEXT if !$lines{$y};
  (my $text = $lines{$y}{text}) =~ s/\e\[[\d;]*m|\xe2\x94\x82| //g;
  return $text eq '' ? $INTO_EMPTY : $INTO_TEXT;
}

sub button_card {
  my ($line, $button, $cell_width, $cell_height) = @_;
  return mark_card('button', $line->{row}, $cell_width, $cell_height) if $button->{text} eq '';
  my ($y, $left, $right) = ($pointer->{y}, map { ($_ + $ICON_OFF_CENTRE) * $cell_width } $button->{from} - 1, $button->{to});
  return ['button', $left, ($y - 1) * $cell_height, $right, $y * $cell_height];
}

sub label_cards {
  my ($cell_width, $cell_height) = @_;
  my $label = place_of_label() or return;
  my @edges = (($label->{from} - 1) * $cell_width, ($label->{y} - 1) * $cell_height - $AROUND_LABEL, $label->{to} * $cell_width, $label->{y} * $cell_height + $AROUND_LABEL);
  return (['label_edge', @edges], ['label', $edges[0] + 1, $edges[1] + 1, $edges[2] - 1, $edges[3] - 1]);
}

# Halfway a row's first two lines, or on its only one.
sub mark_card {
  my ($kind, $y, $cell_width, $cell_height) = @_;
  my $has_second = $lines{ $y + 1 } && $lines{ $y + 1 }{row} eq $lines{$y}{row};
  my $left = $lines{$y}{indent} * $cell_width;
  my $top = ($y - ($has_second ? 0.5 : 1)) * $cell_height;
  return [$kind, $left, $top, $left + $MARK_CELLS * $cell_width, $top + $cell_height];
}

sub mouse {
  my ($button, $x, $y, $let_go) = @_;
  $moved_at = now();
  if ($button == $POINTER_MOVED) { moved($x, $y) }
  elsif ($button == $DRAGGED) { report('drag', place_of_mouse($x, $y)) }
  elsif ($let_go) { report('release', place_of_mouse($x, $y)) if $button == 0 }
  elsif ($BUTTON{$button}) { report($BUTTON{$button}, $x, $y) }
}

# Beside the pane it is on no line: let go there, nothing happens.
sub place_of_mouse {
  points_at(@_);
  return $points ? @_ : (0, 0);
}

sub moved {
  points_at(@_);
  hand_on_focus() if $has_focus && !$points && !$followed;
}

# Rex tells of a pointer beside the pane as at its edge.
sub points_at {
  my ($x, $y) = @_;
  $pointer = { x => $x, y => $y, at => now() };
  $points = !($IS_ON_THE_RIGHT ? $x <= 1 : $x >= (window_size())[1]);
  paint();
}

sub hand_on_focus {
  undef $has_focus;
  report('left', 0, 0);
}

# As the click may become a drag, the mouse is followed until it is let go.
sub gained_focus {
  $has_focus = 1;
  $moved_at = now();
  return if $followed;
  my $told = $pointer && now() - $pointer->{at} < $FRESH_FOR && $pointer;
  my $from = ask_macos() or return hand_on_focus();
  $followed = { from => $from, told => $told, is_heard => 0, input => '' };
}

sub ask_macos {
  my ($rows, $columns, $width, $height) = window_size();
  return if !$width;
  open(my $from, '-|', "exec osascript -l JavaScript '$FOLDER/pointer.js' @{[$width / $columns]} @{[$height / $rows]} @{[$IS_ON_THE_RIGHT ? $columns : '']} 2>/dev/null") or return;
  return $from;
}

sub follow_on {
  return let_go() if !sysread($followed->{from}, $followed->{input}, 4096, length $followed->{input});
  while ($followed->{input} =~ s/^(-?\d+) (-?\d+)(?: (\S+))?\n//) {
    if (defined $3) { pressed_at($1, $2, $3) }
    elsif ($followed->{is_heard}) { dragged_to($1, $2) }
  }
}

sub pressed_at {
  my ($x, $y, $ago) = @_;
  return if $ago > $CLICKED_WITHIN;
  my $told = $followed->{told};
  moved(@{ in_pane($x, $y) }) if !$told;
  $told ||= $pointer;
  @$followed{qw(is_heard at)} = (1, [$told->{x}, $told->{y}]);
  report('focus', @{ $followed->{at} }, int($ago * 1000));
}

sub dragged_to {
  $followed->{at} = [place_of_mouse(@{ in_pane(@_) })];
  report('drag', @{ $followed->{at} });
}

sub in_pane {
  my ($x, $y) = @_;
  return [$x < 1 ? 1 : $x, $y < 0 ? 0 : $y];
}

sub let_go {
  my ($is_heard, $at) = @$followed{qw(is_heard at)};
  close $followed->{from};
  undef $followed;
  $moved_at = now();
  report('release', @$at) if $is_heard;
  hand_on_focus() if !$is_heard || $has_focus && !$points;
}

# Lines move in a pane made smaller or larger, so none is where it was printed, and those below its end are gone.
sub forget_moved_lines {
  my ($rows, $columns) = window_size();
  return if !$rows || "$rows $columns" eq $printed_at;
  $printed_at = "$rows $columns";
  %printed = ();
  print forget_cards();
  delete @lines{ grep { $_ > $rows } keys %lines };
}

# Rows, columns, and the width and height in pixels.
sub window_size {
  my $TIOCGWINSZ = 0x40087468;
  my $size = '';
  ioctl(STDIN, $TIOCGWINSZ, $size) or return;
  return unpack('S4', $size);
}
