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

proc expect_cells {pattern ref n} {
    set got [llength [get_cells -hier -quiet -filter "IS_PRIMITIVE && NAME =~ $pattern && REF_NAME == $ref"]]
    puts "CHECK-CELLS: $pattern $ref = $got (erwartet $n)"
    if {$got != $n} { error "Zellzahl $pattern $ref: $got statt $n" }
}
