# FSM-Based I2C EEPROM Controller

I2C master FSM for a 24Cxx-style EEPROM (8-bit word address): byte write and random read, with START, repeated START, STOP and ACK/NACK handling.

The testbench has a behavioral EEPROM model and checks data, START/STOP counts and the missing-ACK case. The EEPROM's internal write-cycle delay and clock stretching are not modelled or handled.

## Run on EDA Playground
Paste `design.sv` into the Design pane and `testbench.sv` into the Testbench pane, choose SystemVerilog, and run.
