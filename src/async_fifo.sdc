# Timing constraints for tt_um_basuavronil_async_fifo
#
# Derived from LibreLane's base.sdc, extended for two asynchronous clocks:
#   clk        - write clock (Tiny Tapeout system clock)
#   uio_in[2]  - read clock  (external clock on a bidirectional pin)
#
# The two domains only communicate through Gray-coded 2-flop synchronizers
# (and the memory array, which is only read after the write pointer has been
# synchronized), so all paths between them are declared asynchronous.

set wr_clk_port [get_ports clk]
set rd_clk_port [get_ports {uio_in[2]}]

create_clock $wr_clk_port -name clk    -period $::env(CLOCK_PERIOD)
create_clock $rd_clk_port -name rd_clk -period $::env(CLOCK_PERIOD)

set_clock_groups -asynchronous -group [get_clocks clk] -group [get_clocks rd_clk]

set io_delay [expr $::env(CLOCK_PERIOD) * $::env(IO_DELAY_CONSTRAINT) / 100]
puts "\[INFO] Setting input/output delay to: $io_delay"

# Write-domain I/O: data in, write enable, full flag
set_input_delay  $io_delay -clock [get_clocks clk] [get_ports {ui_in[*]}]
set_input_delay  $io_delay -clock [get_clocks clk] [get_ports {uio_in[0]}]
set_output_delay $io_delay -clock [get_clocks clk] [get_ports {uio_out[4]}]

# Read-domain I/O: read enable, data out, empty flag
set_input_delay  $io_delay -clock [get_clocks rd_clk] [get_ports {uio_in[1]}]
set_output_delay $io_delay -clock [get_clocks rd_clk] [get_ports {uo_out[*]}]
set_output_delay $io_delay -clock [get_clocks rd_clk] [get_ports {uio_out[3]}]

# Reset: asynchronous, synchronized separately in each domain
set_input_delay $io_delay -clock [get_clocks clk] [get_ports rst_n]
set_false_path -from [get_ports rst_n]

# Remaining pins are unused or tied off
set_input_delay  $io_delay -clock [get_clocks clk] [get_ports {ena uio_in[3] uio_in[4] uio_in[5] uio_in[6] uio_in[7]}]
set_output_delay $io_delay -clock [get_clocks clk] [get_ports {uio_out[0] uio_out[1] uio_out[2] uio_out[5] uio_out[6] uio_out[7] uio_oe[*]}]

set_max_fanout $::env(MAX_FANOUT_CONSTRAINT) [current_design]
if { [info exists ::env(MAX_TRANSITION_CONSTRAINT)] } {
    set_max_transition $::env(MAX_TRANSITION_CONSTRAINT) [current_design]
}
if { [info exists ::env(MAX_CAPACITANCE_CONSTRAINT)] } {
    set_max_capacitance $::env(MAX_CAPACITANCE_CONSTRAINT) [current_design]
}

if { ![info exists ::env(SYNTH_CLK_DRIVING_CELL)] } {
    set ::env(SYNTH_CLK_DRIVING_CELL) $::env(SYNTH_DRIVING_CELL)
}

set data_inputs [get_ports {ui_in[*] uio_in[0] uio_in[1] uio_in[3] uio_in[4] uio_in[5] uio_in[6] uio_in[7] rst_n ena}]

set_driving_cell \
    -lib_cell [lindex [split $::env(SYNTH_DRIVING_CELL) "/"] 0] \
    -pin [lindex [split $::env(SYNTH_DRIVING_CELL) "/"] 1] \
    $data_inputs

set_driving_cell \
    -lib_cell [lindex [split $::env(SYNTH_CLK_DRIVING_CELL) "/"] 0] \
    -pin [lindex [split $::env(SYNTH_CLK_DRIVING_CELL) "/"] 1] \
    [list $wr_clk_port $rd_clk_port]

set cap_load [expr $::env(OUTPUT_CAP_LOAD) / 1000.0]
puts "\[INFO] Setting load to: $cap_load"
set_load $cap_load [all_outputs]

set_clock_uncertainty $::env(CLOCK_UNCERTAINTY_CONSTRAINT) [all_clocks]
set_clock_transition  $::env(CLOCK_TRANSITION_CONSTRAINT)  [all_clocks]

set_timing_derate -early [expr 1-[expr $::env(TIME_DERATING_CONSTRAINT) / 100.0]]
set_timing_derate -late  [expr 1+[expr $::env(TIME_DERATING_CONSTRAINT) / 100.0]]

if { [info exists ::env(OPENLANE_SDC_IDEAL_CLOCKS)] && $::env(OPENLANE_SDC_IDEAL_CLOCKS) } {
    unset_propagated_clock [all_clocks]
} else {
    set_propagated_clock [all_clocks]
}
