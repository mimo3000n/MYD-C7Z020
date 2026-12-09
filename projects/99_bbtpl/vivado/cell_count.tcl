# cell_count.tcl - Zellen je Instanz nach REF_NAME (auf der geoeffneten impl_1)
# cell_count PATTERN FILE : schreibt "Instanz REF_NAME Anzahl" fuer alle Primitive unter PATTERN
# expect_cells PATTERN REF N : CHECK-CELLS-Zeile, Abbruch bei Abweichung

proc cell_count {pattern file} {
    array set cnt {}
    foreach c [get_cells -hier -quiet -filter "IS_PRIMITIVE && NAME =~ $pattern"] {
        set key "[get_property PARENT $c] [get_property REF_NAME $c]"
        if {[info exists cnt($key)]} { incr cnt($key) } else { set cnt($key) 1 }
    }
    set fh [open $file w]
    puts $fh [format "%-56s %-10s %s" "# Instanz" "REF_NAME" "Anzahl"]
    foreach key [lsort [array names cnt]] {
        puts $fh [format "%-56s %-10s %5d" [lindex $key 0] [lindex $key 1] $cnt($key)]
    }
    close $fh
    puts "CELLS: [array size cnt] Zeilen -> $file"
}

# ff_count PATTERN FILE : Flipflops je Register (Bitindex entfernt), z. B. "x_d_reg 16"
proc ff_count {pattern file} {
    array set cnt {}
    set total 0
    foreach c [get_cells -hier -quiet -filter "IS_PRIMITIVE && REF_NAME =~ FD* && NAME =~ $pattern"] {
        set n [get_property NAME $c]
        regsub {^.*/inst/} $n {} n
        regsub {\[[0-9]+\]} $n {} n
        if {[info exists cnt($n)]} { incr cnt($n) } else { set cnt($n) 1 }
        incr total
    }
    set fh [open $file w]
    puts $fh [format "%-48s %s" "# Register" "FFs"]
    foreach key [lsort [array names cnt]] { puts $fh [format "%-48s %5d" $key $cnt($key)] }
    puts $fh [format "%-48s %5d" "# Summe" $total]
    close $fh
    puts "FFS: $total Flipflops in [array size cnt] Registern -> $file"
}

proc expect_cells {pattern ref n} {
    set got [llength [get_cells -hier -quiet -filter "IS_PRIMITIVE && NAME =~ $pattern && REF_NAME == $ref"]]
    puts "CHECK-CELLS: $pattern $ref = $got (erwartet $n)"
    if {$got != $n} { error "Zellzahl $pattern $ref: $got statt $n" }
}
