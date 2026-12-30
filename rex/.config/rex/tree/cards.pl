# The pictures of the tree (Kitty's graphics protocol): the rounded, see-through cards behind its text, as a cell can only
# be filled whole, and the marks of its chats, as text can't stand between two lines. Every measure is in points; a card is
# { kind, left, top, right, bottom }, and a mark one of the kind "mark:GROUP:FRAME:COLOR" (look.lua).
use strict;
use warnings;
use Compress::Zlib ();
use List::Util qw(min max);
use MIME::Base64 ();
use POSIX qw(floor ceil);

# For a sharp edge on a Retina screen.
my $PIXELS = 2;
my $COLOR = "\xcd\xd6\xf4";
# opacity: of 255, by eye beside herdr's: Rex shows them fainter than they are. The name of a dragged chat lies on a
# card of its own (z), which hides what is under it.
my %LOOK = (
  selected => { opacity => 0x30, radius => 6 },
  hovered => { opacity => 0x24, radius => 6 },
  button => { opacity => 0x48, radius => 4 },
  label_edge => { opacity => 0xff, radius => 6, color => "\x58\x5b\x70", z => -2 },
  label => { opacity => 0xff, radius => 5, color => "\x18\x18\x25", z => -1 },
);
my $UNDER_LABEL = -3;
# A mark is drawn in a field of 24 by 20, in dots { x, y, radius }, rings { x, y, radius, thickness } and strokes
# { from x, from y, to x, to y, thickness }.
my @RESTING = map { [$_, 12, 1.1] } 2, 6, 10, 14, 18, 22;
my %MARK = (
  idle => sub { return { dots => [map { [$_->[0], 10, 1.1] } @RESTING] } },
  # A raised block that slides along and back.
  working => sub { my $x = 2 + 8 * (0, 1, 2, 1)[$_[0] - 1]; return { dots => [@RESTING, [$x, 8, 1.1], [$x + 4, 8, 1.1]] } },
  # Braille's question sign, off for a beat.
  blocked => sub { return { dots => [@RESTING, $_[0] < 4 ? [10, 8, 1.1] : ()] } },
  done => sub { return { rings => [[12, 10, 5.4, 1.3]], strokes => [[9.6, 10.2, 11.3, 11.9, 1.3], [11.3, 11.9, 14.5, 8.3, 1.3]] } },
  ended => sub { return { rings => [[12, 10, 4, 1.2]] } },
  # A prompt.
  shell => sub { return { strokes => [[7, 6.5, 10.5, 10, 1.3], [10.5, 10, 7, 13.5, 1.3], [12.5, 13.5, 17, 13.5, 1.3]] } },
);
# As the terminal has them: { shape => number } of the pictures, { name => { picture, number } } of the cards.
my (%pictures, %placed);
my $placements = 0;

# What to print so that these cards show and no others. The cell's size, then the pane's in cells.
sub show_cards {
  my ($cell_width, $cell_height, $columns, $rows, @cards) = @_;
  my %wanted = map { join(' ', @$_) => $_ } @cards;
  my $printed = '';
  for my $name (grep { !$wanted{$_} } keys %placed) {
    my ($picture, $number) = @{ delete $placed{$name} };
    $printed .= graphics("a=d,d=i,i=$picture,p=$number");
  }
  for my $name (grep { !$placed{$_} } sort keys %wanted) { $printed .= place($name, $wanted{$name}, $cell_width, $cell_height, $columns, $rows) }
  return $printed;
}

sub forget_cards {
  %pictures = %placed = ();
  return graphics('a=d,d=A');
}

# A picture covers whole cells, the card some of it.
sub place {
  my ($name, $card, $cell_width, $cell_height, $columns, $rows) = @_;
  my ($kind, $left, $top, $right, $bottom) = @$card;
  my ($column, $row) = (max(0, floor($left / $cell_width)), max(0, floor($top / $cell_height)));
  my $across = min($columns, ceil($right / $cell_width)) - $column;
  my $down = min($rows, ceil($bottom / $cell_height)) - $row;
  my ($x, $y) = ($column * $cell_width, $row * $cell_height);
  my @shape = ($kind, $across * $cell_width, $down * $cell_height, max(0, $left - $x), max(0, $top - $y), $right - $x, min($bottom - $y, $down * $cell_height));
  my $sent = $pictures{"@shape"} ? '' : send_picture(@shape);
  my $number = ++$placements;
  $placed{$name} = [$pictures{"@shape"}, $number];
  my $z = $LOOK{$kind} && $LOOK{$kind}{z} || $UNDER_LABEL;
  # Below the text (z), and the cursor stays (C).
  return $sent . "\e[" . ($row + 1) . ';' . ($column + 1) . 'H' . graphics("a=p,i=$pictures{\"@shape\"},p=$number,c=$across,r=$down,z=$z,C=1");
}

sub send_picture {
  my ($kind, @measures) = @_;
  my ($width, $height, @edges) = map { floor($_ * $PIXELS) } @measures;
  my $picture = $pictures{"$kind @measures"} = 1 + keys %pictures;
  my $data = MIME::Base64::encode_base64(Compress::Zlib::compress($kind =~ /^mark:/ ? mark_pixels($kind, $width, $height, @edges) : pixels($LOOK{$kind}, $width, $height, @edges)), '');
  my @parts = $data =~ /.{1,4096}/g;
  my $sent = '';
  for my $i (0 .. $#parts) {
    my $about = $i == 0 ? "a=t,f=32,o=z,i=$picture,s=$width,v=$height," : '';
    $sent .= graphics($about . 'm=' . ($i < $#parts ? 1 : 0), $parts[$i]);
  }
  return $sent;
}

# q=2: the terminal answers nothing, which would arrive as typed keys.
sub graphics {
  my ($about, $data) = @_;
  return "\e_Gq=2,$about" . (defined $data ? ";$data" : '') . "\e\\";
}

sub pixels {
  my ($look, $width, $height, $left, $top, $right, $bottom) = @_;
  my $clear = "\0" x 4;
  my ($color, $radius) = ($look->{color} || $COLOR, $look->{radius} * $PIXELS);
  my %line_at;
  my $pixels = '';
  for my $y (0 .. $height - 1) {
    if ($y < $top || $y >= $bottom) { $pixels .= $clear x $width; next }
    my $depth = min($y - $top, $bottom - 1 - $y, $radius);
    $line_at{$depth} ||= $clear x $left . card_line($color, $look->{opacity}, $radius, $depth, $right - $left) . $clear x ($width - $right);
    $pixels .= $line_at{$depth};
  }
  return $pixels;
}

# A line of the card, so deep below its nearest edge.
sub card_line {
  my ($color, $opacity, $radius, $depth, $length) = @_;
  my @corner = map { $color . chr(floor($opacity * covered($radius, $_, $depth))) } 0 .. $radius - 1;
  return join('', @corner) . ($color . chr $opacity) x ($length - 2 * $radius) . join('', reverse @corner);
}

# How much of a corner's pixel the card covers, 0 to 1.
sub covered {
  my ($radius, $x, $y) = @_;
  return 1 if $y >= $radius;
  my $distance = sqrt(($radius - $x - 0.5)**2 + ($radius - $y - 0.5)**2);
  return max(0, min(1, $radius + 0.5 - $distance));
}

sub mark_pixels {
  my ($kind, $width, $height, $left, $top) = @_;
  my (undef, $group, $frame, $color) = split /:/, $kind;
  my $drawing = $MARK{$group}->($frame);
  my $rgb = pack 'H6', $color;
  my $pixels = '';
  for my $y (0 .. $height - 1) {
    for my $x (0 .. $width - 1) {
      my $outside = distance_to($drawing, ($x + 0.5 - $left) / $PIXELS, ($y + 0.5 - $top) / $PIXELS);
      $pixels .= $rgb . chr(floor(255 * max(0, min(1, 0.5 - $outside * $PIXELS))));
    }
  }
  return $pixels;
}

# From a point to the nearest part of the drawing; less than 0 inside one.
sub distance_to {
  my ($drawing, $x, $y) = @_;
  return min(
    (map { sqrt(($x - $_->[0])**2 + ($y - $_->[1])**2) - $_->[2] } @{ $drawing->{dots} || [] }),
    (map { abs(sqrt(($x - $_->[0])**2 + ($y - $_->[1])**2) - $_->[2]) - $_->[3] / 2 } @{ $drawing->{rings} || [] }),
    (map { distance_to_line($x, $y, @$_[0 .. 3]) - $_->[4] / 2 } @{ $drawing->{strokes} || [] }),
  );
}

sub distance_to_line {
  my ($x, $y, $from_x, $from_y, $to_x, $to_y) = @_;
  my ($across, $down) = ($to_x - $from_x, $to_y - $from_y);
  my $along = max(0, min(1, (($x - $from_x) * $across + ($y - $from_y) * $down) / ($across**2 + $down**2)));
  return sqrt(($x - $from_x - $along * $across)**2 + ($y - $from_y - $along * $down)**2);
}

1;
