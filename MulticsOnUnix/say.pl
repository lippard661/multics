#!/usr/bin/perl
#
# say.pl - print a random saying, the sayings matching a string, or echo
#          text, optionally through pig Latin and/or a translator.
#
# A port of the Multics command `say` (Jim Lippard, compiled 26 Feb 1984)
# to Unix and macOS.  Named say.pl so as not to collide with Apple's
# /usr/bin/say.
#
# Ported from:
#   say.pl1              reconstructed from bound_say_ by disassembly
#   pig_latin_.pl1       Jim Lippard, last compiled 7 July 1982
#   say_rot13_.pl1       Jim Lippard, last compiled 5 June 1985
#   say_sdrawkcab_.pl1   Jim Lippard, last compiled 15 July 1982
#   fixed_to_english_.pl1  SIPB, MIT, (c) 1974
#   read_roman, from comp_break_ctls_.pl1 (Multics `compose`)
#
# Not ported, by request: auto_bye, say_french_, say_german_, say_japanese_.
#
# Points where this departs from the PL/I are marked PORT.
#
# Perl port 26 December 2026 by Claude Opus 5.

use strict;
use warnings;

our $VERSION = '1.0';

my $ME = 'say.pl';

# ---------------------------------------------------------------- state

my ($pig, $applying, $counting, $searching, $string_mode, $have_text,
    $num_seen, $roman_ok) = (0) x 8;
my $search_string = '';
my $apply_entry;                # code ref, set by -apply
my $path_arg;                   # -pathname argument, if any
my @text;                       # accumulated command-line text

# PORT: the PL/I accumulates into one char (5000) varying with a leading
# blank and then does substr (text, 2) to drop it.  A list joined with a
# single blank is the same string with no magic offset.

# ------------------------------------------------- fixed_to_english_.pl1

my @ONES  = qw(zero one two three four five six seven eight nine);
my @TEENS = qw(ten eleven twelve thirteen fourteen fifteen sixteen
               seventeen eighteen nineteen);
my @TENS  = ('', 'ten', 'twenty', 'thirty', 'forty', 'fifty', 'sixty',
             'seventy', 'eighty', 'ninety');

# fixed bin (35), which is what cv_dec_check_ delivers and what
# fixed_to_english_ takes.  An argument outside this range is not a number
# to say.pl1 either -- cv_dec_check_ fails and it becomes literal text.
use constant FB35_MIN => -34359738368;
use constant FB35_MAX =>  34359738367;

sub small_conv {
    # fixed_to_english_'s internal small_conv, verbatim in structure.
    my ($val, $word) = @_;
    while (1) {
        return if $val == 0;
        if ($val < 10)  { push @$word, $ONES[$val];        return }
        if ($val < 20)  { push @$word, $TEENS[$val - 10];  return }
        if ($val < 100) {
            push @$word, $TENS[int($val / 10)];
            $val -= 10 * int($val / 10);
            next;
        }
        push @$word, $ONES[int($val / 100)], 'hundred';
        $val -= 100 * int($val / 100);
    }
}

sub fixed_to_english {
    my ($value, $minus_word) = @_;
    $minus_word = 'minus' unless defined $minus_word;

    return 'zero' if $value == 0;

    # The PL/I has a hardcoded string for the most negative fixed bin (35),
    # because negating it overflows.  Perl has no such limit, so the general
    # path below handles it -- and produces the same words.
    my @word;
    if ($value < 0) {
        push @word, $minus_word;
        $value = -$value;
    }

    while (1) {
        if ($value < 1000)       { small_conv($value, \@word); last }
        if ($value < 1_000_000) {
            small_conv(int($value / 1000), \@word);
            $value %= 1000;
            push @word, 'thousand';
            next;
        }
        if ($value < 1_000_000_000) {
            small_conv(int($value / 1_000_000), \@word);
            $value %= 1_000_000;
            push @word, 'million';
            next;
        }
        small_conv(int($value / 1_000_000_000), \@word);
        $value %= 1_000_000_000;
        push @word, 'billion';
    }
    return join ' ', @word;
}

# ------------------------------------------- read_roman, from `compose`

my %RVAL = (i => 1, v => 5, x => 10, l => 50, c => 100, d => 500, m => 1000);

sub read_roman {
    # comp_break_ctls_$read_roman.  Case must be uniform: compose selects
    # its table with verify (val, "ixcmvld") or verify (val, "IXCMVLD"), so
    # a mixed-case string is not a numeral.  The subtractive rule is one
    # step only -- "Luckily, Roman numbering defined only one such
    # subtraction!"  Form is not checked: IIII parses, as it does there.
    #
    # PORT: compose returns 1000 * rval for its own vertical units.  Dropped.
    my ($s) = @_;
    return undef unless length $s;
    return undef unless $s =~ /^[ixcmvld]+$/ || $s =~ /^[IXCMVLD]+$/;

    my @c = map { $RVAL{lc $_} } split //, $s;
    my $val = 0;
    for (my $i = 0; $i < @c; $i++) {
        if ($i < $#c && $c[$i + 1] > $c[$i]) {
            $val += $c[$i + 1] - $c[$i];
            $i++;
        }
        else { $val += $c[$i] }
    }
    return $val;
}

# -------------------------------------------------------- pig_latin_.pl1

my $VOWELS = 'aeiouAEIOU';      # note: y is not a vowel here
my $LETTERS = 'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ';

sub pig_latin {
    # Faithful port.  The PL/I manages a buffer in the system free area and
    # grows it on demand; Perl appends to a string, so RESTART and the
    # allocate/free bookkeeping have no analogue and are gone.  The word
    # rules below are unchanged.
    my ($in) = @_;
    my $out = '';

    while (length $in) {
        if ($in =~ s/^([^a-zA-Z]+)//) {     # copy non-letters unchanged
            $out .= $1;
            next;
        }
        $in =~ s/^([a-zA-Z]+)//;
        my $word = $1;
        my $wl = length $word;

        # v: position (1-based) of the first vowel, skipping a "u" that
        # follows a "q".  "qu" is a consonant cluster wherever in the word
        # it falls: quick -> ickquay, squid -> idsquay.
        #
        # say.pl1 tested only v = 2, so the pair was recognised at the
        # start of a word and nowhere else, and squid came out uidsqay.
        # Fixed here and in pig_latin_.pl1, 26 December 2026.
        my $v = 0;
        my $k = 0;
        while ($k < $wl) {
            my $ch = substr($word, $k, 1);
            if (index($VOWELS, $ch) < 0) { $k++; next }
            if ($k > 0 && lc($ch) eq 'u'
                    && lc(substr($word, $k - 1, 1)) eq 'q') {
                $k++;
                next;
            }
            $v = $k + 1;
            last;
        }

        # A word that is nothing but "qu" has no vowel left once the pair is
        # taken as a consonant.  say.pl1 made it vowel-initial, giving quay,
        # and that is kept.
        $v = 1 if $v == 0 && $wl == 2 && lc($word) eq 'qu';

        my $has_lower = ($word =~ /[a-z]/) ? 1 : 0;

        if ($v == 0 || $wl == 1) {          # no vowel, or one letter: as-is
            $out .= $word;
        }
        elsif ($v == 1) {                   # starts with a vowel
            $out .= $word . ($has_lower ? 'ay' : 'AY');
        }
        else {                              # move the leading consonants
            my $n = $wl - $v + 1;
            my @o = split //, substr($word, $v - 1) . substr($word, 0, $v - 1);
            my $suffix;
            if (!$has_lower) { $suffix = 'AY' }
            else {
                $suffix = 'ay';
                # If the word was capitalised and the first vowel is lower
                # case, swap the two so the result stays capitalised:
                # Hello -> Ellohay, not elloHay.
                my $first = substr($word, 0, 1);
                my $vowel = substr($word, $v - 1, 1);
                if ($first =~ /[A-Z]/ && $vowel =~ /[a-z]/) {
                    $o[0]  = uc $vowel;
                    $o[$n] = lc $first;
                }
            }
            $out .= join('', @o) . $suffix;
        }
    }
    return $out;
}

# -------------------------------------------------------- the translators

my %BUILTIN = (
    rot13     => sub {
        my ($t) = @_;
        $t =~ tr/a-zA-Z/n-za-mN-ZA-M/;
        return $t;
    },
    sdrawkcab => sub {
        my ($t) = @_;
        $t = reverse $t;
        $t =~ s/^\s+//;                 # ltrim (reverse (text))
        return $t;
    },
);

sub translator_dirs {
    my @d;
    push @d, split /:/, $ENV{SAY_TRANSLATORS} if $ENV{SAY_TRANSLATORS};
    push @d, "$ENV{HOME}/.say/translators" if $ENV{HOME};
    require File::Basename;
    push @d, File::Basename::dirname(__FILE__);
    return @d;
}

sub find_translator {
    # hcs_$make_entry (null (), seg_name, entry_name, apply_entry, code)
    # resolves a name in the search rules at run time.  The nearest Unix
    # analogue: a built-in, a Perl module entry as MODULE$SUB, or a file
    # in the translator search path that evaluates to a code ref.
    my ($name) = @_;

    if ($name =~ /\$/) {                    # seg$entry
        my ($mod, $sub) = split /\$/, $name, 2;
        $mod =~ s/-/::/g;
        eval "require $mod; 1" or return (undef, "cannot load $mod: $@");
        my $cv = $mod->can($sub) or return (undef, "$mod has no entry $sub");
        return ($cv, undef);
    }

    return ($BUILTIN{$name}, undef) if $BUILTIN{$name};

    require File::Spec;
    for my $dir (translator_dirs()) {
        for my $base ("say_$name.pl", "$name.pl") {
            my $file = "$dir/$base";
            next unless -f $file;
            # do EXPR searches @INC for a relative path, and "." has not
            # been in @INC since 5.26, so make it absolute first.
            $file = File::Spec->rel2abs($file);
            my $cv = do $file;
            return (undef, "$file: $@") if $@;
            return (undef, "$file: $!") if !defined $cv && $!;
            return (undef, "$file did not return a code ref")
                unless ref $cv eq 'CODE';
            return ($cv, undef);
        }
    }
    return (undef, "no translator named $name");
}

# --------------------------------------------------------- the say file

use constant DEFAULT_SAY_FILE => '/usr/local/share/say/say.text';

sub say_path_dirs {
    # Searched in order; the default below is the last word.
    my @d;
    push @d, split /:/, $ENV{SAY_PATH} if $ENV{SAY_PATH};
    if ($ENV{HOME}) {
        push @d, "$ENV{HOME}/lib/say", "$ENV{HOME}/.say";
    }
    push @d, '/usr/local/share/say', '/usr/share/say';
    return @d;
}

sub resolve_say_file {
    my ($arg) = @_;

    if (defined $arg) {
        # say.pl1: a pathname containing ">" is taken as given; a bare name
        # goes through the "say" search list.  "/" is the Unix separator.
        return $arg if $arg =~ m{/};
        for my $dir (say_path_dirs()) {
            return "$dir/$arg" if -f "$dir/$arg";
        }
        return $arg;                        # let the open fail with its name
    }

    return $ENV{SAY_FILE} if $ENV{SAY_FILE};
    for my $dir (say_path_dirs()) {
        return "$dir/say.text" if -f "$dir/say.text";
    }
    return DEFAULT_SAY_FILE;
}

sub read_sayings {
    # say.text holds one saying per record, each ending with NUL newline.
    # say.pl1 indexes the file in place and the stored saying therefore
    # begins at the newline of the previous separator, which emit then
    # strips with ltrim (es, NL || TAB).  Splitting on NUL and trimming
    # gives the same strings.
    my ($file) = @_;
    open my $fh, '<', $file
        or complain("$!  $file");
    local $/;
    my $data = <$fh>;
    close $fh;

    complain("Zero length segment.  $file") unless length $data;

    my $lines = ($data =~ tr/\n//);
    my @sayings = split /\0/, $data, -1;
    pop @sayings if @sayings && $sayings[-1] =~ /\A\s*\z/;
    return (\@sayings, $lines);
}

# clean: remove /* ... */ comments, then trim blanks.  say.pl1 applies this
# to sayings from the file, never to text from the command line.
sub clean {
    my ($s) = @_;
    while (1) {
        my $open = index($s, '/*');
        last if $open < 0;
        my $close = index($s, '*/');
        last if $close < 0;                 # the original loops forever here
        $s = substr($s, 0, $open) . substr($s, $close + 2);
    }
    $s =~ s/\A +//;
    $s =~ s/ +\z//;
    return $s;
}

sub blank { return $_[0] !~ /[^ ]/ }        # verify (s, " ") = 0

# emit: one saying, through pig Latin and/or the -apply entry.
sub emit {
    my ($s) = @_;
    $s = pig_latin($s) if $pig;
    $s = $apply_entry->($s) if $applying;
    $s =~ s/\A[\n\t]+//;                    # ltrim (es, NL || TAB)
    print $s, "\n";
}

sub complain {
    my ($msg) = @_;
    print STDERR "$ME: $msg\n";
    exit 1;
}

sub usage {
    my $default = DEFAULT_SAY_FILE;
    print <<"END";
usage: $ME [-cprh] [-a name] [-f file] [-s string] [--] [text ...]

  -p, --pig-latin         put the output through pig Latin
  -a, --apply=NAME        put the output through a translator
  -r, --roman             read a roman numeral argument as a number
  -c, --count             report the say file's pathname, sayings and lines
  -s, --search=STRING     print every saying containing STRING
  -f, --file=PATH         use PATH instead of the default say file
      --string            treat the rest of the arguments as text
      --                  same as --string; end of options
  -h, --help              this
  -V, --version           version

With no text and no options, prints one saying at random.
A decimal argument is spoken in English: $ME 1985
With --roman, a roman numeral is too:    $ME --roman MCMLXXXV

Built-in translators: @{[ join ', ', sort keys %BUILTIN ]}

The say file is \$SAY_FILE if set, else say.text in the first of
\$SAY_PATH, ~/lib/say, ~/.say, /usr/local/share/say, /usr/share/say that
has one, else $default.

Translators are found in \$SAY_TRANSLATORS then ~/.say/translators, as
say_NAME.pl or NAME.pl evaluating to a code ref.  --apply MODULE\$SUB
calls a sub in a Perl module instead.
END
    exit 0;
}

# --------------------------------------------------------------- arguments
#
# Unix option syntax: long options with two hyphens, --opt=value accepted,
# single-letter short forms, and -- to end options.  The say.pl1 semantics
# underneath are unchanged, including the asymmetry in the --count
# consistency check: --count after --pig-latin or --search is refused, but
# --pig-latin after --count is accepted, because only --count tests the
# other two.

my @argv = @ARGV;
while (@argv) {
    my $arg = shift @argv;

    if ($string_mode) { push @text, text_arg($arg); next }

    my $val;                                    # from --opt=value
    if ($arg =~ /\A(--[^=]+)=(.*)\z/s) { ($arg, $val) = ($1, $2) }

    # the argument of an option that takes one
    my $take = sub {
        my ($name) = @_;
        my $v = defined $val ? $val : shift @argv;
        complain("option $name requires an argument") unless defined $v;
        return $v;
    };

    if ($arg eq '--' || $arg eq '--string') {
        $string_mode = 1;
    }
    elsif ($arg eq '--pig-latin' || $arg eq '--pig' || $arg eq '-p') {
        $pig = 1;
    }
    elsif ($arg eq '--apply' || $arg eq '-a') {
        my $name = $take->('--apply');
        $applying = 1;
        my ($cv, $err) = find_translator($name);
        complain($err) unless $cv;
        $apply_entry = $cv;
    }
    elsif ($arg eq '--roman' || $arg eq '-r') {
        $roman_ok = 1;
    }
    elsif ($arg eq '--count' || $arg eq '-c') {
        complain("inconsistent options: $arg") if $searching || $pig;
        $num_seen = $counting = 1;
    }
    elsif ($arg eq '--file' || $arg eq '--pathname' || $arg eq '-f') {
        $path_arg = $take->('--file');
    }
    elsif ($arg eq '--search' || $arg eq '-s') {
        complain("inconsistent options: $arg") if $counting;
        $num_seen = 1;
        $searching = 1;
        $search_string = $take->('--search');
    }
    elsif ($arg eq '--help' || $arg eq '-h') {
        usage();
    }
    elsif ($arg eq '--version' || $arg eq '-V') {
        print "$ME $VERSION\n";
        exit 0;
    }
    else {
        push @text, text_arg($arg);
    }
}

sub text_arg {
    my ($arg) = @_;
    complain("inconsistent options: $arg") if $num_seen;

    # cv_dec_check_: an optionally signed decimal integer, in range for
    # fixed bin (35).  Anything else falls through to literal text.
    if ($arg =~ /\A[-+]?[0-9]+\z/
            && $arg >= FB35_MIN && $arg <= FB35_MAX) {
        $have_text = 1;
        return fixed_to_english($arg + 0, 'negative');
    }

    # PORT: roman numerals have no precedent in say.pl1 -- it calls
    # cv_dec_check_ and nothing else -- so they are behind --roman rather
    # than detected.  Too many English words are built only from IVXLCDM
    # (MIX, MILD, CIVIL, VIVID, DILL, and the pronoun I) for bare detection
    # to be safe.
    if ($roman_ok) {
        my $n = read_roman($arg);
        if (defined $n) {
            $have_text = 1;
            return fixed_to_english($n, 'negative');
        }
    }

    if (substr($arg, 0, 1) eq '-' && !$string_mode) {
        complain("Unrecognized control argument.  $arg");
    }
    $have_text = 1;
    return $arg;
}

# --------------------------------------------------------------- the work

if ($counting) {
    my $file = resolve_say_file($path_arg);
    my ($sayings, $lines) = read_sayings($file);
    printf "Pathname:  %s\nSayings:   %d\nLines:     %d\n",
        $file, scalar(@$sayings), $lines;
}
elsif ($have_text) {
    emit(join ' ', @text);
}
elsif ($searching) {
    my $file = resolve_say_file($path_arg);
    my ($sayings) = read_sayings($file);
    my $matched = 0;
    my $want = $search_string;
    $want =~ s/ +\z//;                      # rtrim (search_string)
    for my $raw (@$sayings) {
        my $s = clean($raw);
        if (index($s, $want) >= 0 && !blank($s)) {
            $matched = 1;
            emit($s);
        }
    }
    unless ($matched) {
        print STDERR "$ME: No matches. $search_string\n";
        exit 1;
    }
}
else {
    my $file = resolve_say_file($path_arg);
    my ($sayings) = read_sayings($file);
    exit 0 unless @$sayings;                # say.pl1 would divide by zero

    # PORT: say.pl1 picks with mod (clock (), count) + 1 and retries on a
    # blank saying.  rand() is a better source than the clock's low bits;
    # the retry is kept, bounded, as the reconstruction bounded it.
    my $s;
    for (1 .. 1000) {
        my $c = clean($sayings->[int rand @$sayings]);
        if (!blank($c)) { $s = $c; last }
    }
    exit 0 unless defined $s;
    emit($s);
}

exit 0;
