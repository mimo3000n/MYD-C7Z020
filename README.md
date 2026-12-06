# MYD-C7Z020-V2 
MYD-C7Z020 experience - WORK IN PROGRESS!!!

---



# PetaLinux 2024.2 Build Guide for MYIR MYD-C7Z020, FPGA JTAG development, FOSS, ........

This guide documents the setup and build process for the MYIR XC7Z020  V2 Development Board. It includes specific fixes for **Ubuntu 24.x** environments to compile Petalinux, change default boot, setup and use JTAG header and common resource-related petalinux build failures.

---

## 🔬 FPGA learning projects (Verilog, AXI4-Lite, web dashboards)

Projects 15–20 build up digital logic on this board, from the JK flip-flop to clock-domain crossing with a ring oscillator, each with RTL, testbenches, Vivado build, Python backend and web dashboard: **[overview and reading order](projects/README.md)**.

---

## MYD-C7Z010/20-V2 Dev. Board - Overview

<img width="1278" height="761" alt="image" src="https://github.com/user-attachments/assets/9509363e-7fda-48af-a7ff-b3abf423a6fd" />



<img width="1366" height="1063" alt="image" src="https://github.com/user-attachments/assets/d7e3734c-78bf-4b1f-a2fb-caf1b92b548a" />

### SOM Module

<img width="928" height="499" alt="image" src="https://github.com/user-attachments/assets/f44fd6ca-12ac-4571-9c93-4ab0e2e19329" />


---

## My Environment

### 1. The board - MYD-C7Z010/20-V2 Dev. Board, Artikel MYD-C7Z020-V2-4E1D-766-I

<img width="709" height="1261" alt="image" src="https://github.com/user-attachments/assets/83d507e6-87a4-4031-90fb-e7e2763e9e9b" />

---------------
# ⚙️ Setup and first boot
---------------

[Click to expand: ⚙️ Setup and first boot](SETUP_FIRST_BOOT.md)

-----------------
# 🏗️ U-Boot Configuration Guide: Deactivating Autoboot
-----------------

[Click to expand: 🏗️ U-Boot Configuration Guide: Deactivating Autoboot](U-BOOT_CONFIG.md)

---------------------
# 🛠 System Preparation (Ubuntu 24.04)
--------------------

[Click to expand: 🏗️ 🛠 System Preparation (Ubuntu 24.04)](SYSTEM_PREPARATION.md)


---
## 🚀 JTAG Setup and Programming Guide
---
[Click to expand: JTAG Setup and Configuration Giuide ](JTAG.md)

---
## 🕹️ Controlling the Zynq-7000 PS via OpenOCD
---
[Click to expand - 🕹️ Controlling the Zynq-7000 PS via OpenOCD](OPENOCD_PS_CONTROL.md)

---

# 🦮 OpenOCD Guide: Xilinx Zynq-7020

[Click to expand - 🦮 OpenOCD Guide Xilinx Zynq-7020](OPENOCD_GUIDE.md)

---
