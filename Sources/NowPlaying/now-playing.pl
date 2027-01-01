#!/usr/bin/perl
# Loads the small library beside this file. See helper.swift for why perl is used.
use strict;
use warnings;
use DynaLoader;
my $lib = shift or die "no library\n";
my $handle = DynaLoader::dl_load_file($lib, 0) or die DynaLoader::dl_error();
my $symbol = DynaLoader::dl_find_symbol($handle, "daydot_now_playing") or die DynaLoader::dl_error();
DynaLoader::dl_install_xsub("main::run", $symbol);
run();
