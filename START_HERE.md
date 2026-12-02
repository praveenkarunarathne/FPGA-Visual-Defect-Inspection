# Nexys A7-100T Box Detector: Windows setup

## 1. USB, UART සහ COM කියන්නේ තුනක්

```text
Laptop / Python -> USB cable -> PROG UART (J6) port on Nexys A7
                               -> board එකේ FTDI converter chip
                               -> FPGA එකේ Verilog UART receiver
```

- **USB**: laptop එකයි board එකයි සම්බන්ධ කරන cable එක සහ ඒ cable එකේ data යවන USB ක්‍රමය.
- **UART** (Universal Asynchronous Receiver/Transmitter): data bits එකින් එක යවන්න සහ ගන්න ක්‍රමය. මේ project එකේ UART Receiver / Transmitter Verilog වලින් ලියලා FPGA එක ඇතුළේ ක්‍රියා කරනවා.
- **FTDI chip**: USB data හා UART signals අතර මාරු කරන chip එක. මේක දැනටමත් board එකේ තියෙන නිසා USB-to-UART adapter එකක් හෝ අමතර wires ඕන නෑ.
- **COM5**: Windows වල serial connection එකට දෙන නමක්. අංකය වෙනස් වෙන්න පුළුවන්. COM කියන්නේ භෞතික socket එකක් නෙවෙයි.

එකම cable එකෙන් දේවල් දෙකක් වෙනවා: **Vivado → JTAG → FPGA circuit එක load කරනවා.** **Python → UART → load කරපු circuit එකට photo data යවනවා.** JTAG කියන්නේ FPGA එක program කරන්න භාවිත කරන වෙනම interface එක. අලුත් photo එකකට අලුත් bitstream එකක් හදන්න ඕන නෑ.

## 2. Cable එක ගහලා Windows එකට board එක පේනවද බලන්න

1. ZIP එකට right-click → **Extract All…**. ZIP එක ඇතුළෙන්ම files run කරන්න එපා. පහසුවට project එක short path එකකට extract කරන්න, උදා: C:\hdl.
2. Nexys A7 එකේ **PROG UART (J6)** කියන **Micro-USB** port එකට **data cable** එක ගහන්න. USB-A socket එකට නෙවෙයි. Charge-only cable එකකින් communication වෙන්නේ නෑ.
3. Board power switch එක ON කරන්න. Power LED එක නොදැල්වුණොත්, USB power භාවිත කරන board එකක JP3 power selector එක USB පැත්තේද කියලා **power OFF කරලා** බලන්න. Lab එකේ external supply setup එක වෙනස් කරන්න කලින් lab staff ගෙන් අහන්න.
4. Start → **Device Manager** → **Ports (COM & LPT)**. Cable එක unplug/replug කරලා පේන `USB Serial Port (COM…)` අංකය ලියාගන්න.
5. COM port එක පේන්නේ නැත්නම්: known-good data cable එකක් සහ direct laptop port එකක් try කරන්න. Device Manager එකේ **Other devices** යටතේ yellow warning තියෙනවද බලන්න. FTDI Virtual COM Port driver සහ Vivado cable driver වෙනම වැඩ දෙකකට. [FTDI VCP](https://ftdichip.com/drivers/vcp-drivers/) · [Nexys A7 manual](https://digilent.com/reference/_media/reference/programmable-logic/nexys-a7/nexys-a7_rm.pdf)

COM එක පෙනුණාට FPGA circuit එක හරි කියලා තහවුරු වෙන්නේ නෑ. ඒක Step 4 එකෙන් බලනවා.

## 3. PC software සහ Vivado projects දෙක

**PowerShell** එක `README.md` සහ `rtl` folder එක තියෙන `box` folder එකේ open කරන්න. File Explorer address bar එකේ `powershell` type කර Enter දෙන්න පුළුවන්.

```powershell
py --version
py -m pip install -r requirements.txt
py -m serial.tools.list_ports -v
```

`py` හම්බවෙන්නේ නැත්නම් `python --version` බලන්න. ඒක වැඩ නම් commands වල `py` වෙනුවට `python` භාවිත කරන්න. දෙකම නැත්නම් [Python for Windows](https://www.python.org/downloads/windows/) install කරන්න.

**Vivado** open කරන්න. Lab PC එකේ Vivado දැනටමත් තියෙනවා නම් නැවත install කරන්න ඕන නෑ. Installer භාවිත කරනවා නම් **Artix-7 device support** සහ **cable drivers** තෝරන්න. Vivado එකේ project එකක් open නම් **File → Close Project**. පහළ **Tcl Console** එකේ මෙහෙම type කරන්න. C:/hdl/box කියන කොටස ඔයාගේ ඇත්ත folder path එකට වෙනස් කරන්න. Windows පාරටත් මෙතන forward slashes භාවිත කරන්න.

```tcl
source {C:/hdl/box/vivado/create_projects.tcl}
```

මේක projects දෙකක් හදනවා. **echo** project එක මුලින් open වෙයි. Part එක `xc7a100tcsg324-1`. XDC කියන්නේ Verilog එකේ port name එක board එකේ ඇත්ත pin number එකට සම්බන්ධ කරන file එක. Echo එකට සහ full detector එකට වෙනම XDC තියෙන නිසා ports අතින් තෝරන්න ඕන නෑ.

## 4. පළමු සැබෑ hardware test එක: A → B

1. Echo project එකේ **Generate Bitstream** click කරන්න. Synthesis සහ implementation run කරන්න අහනවා නම් OK. Bitstream කියන්නේ FPGA එක ඇතුළේ සකස් වෙන්න ඕන circuit එක විස්තර කරන file එක.
2. **Open Hardware Manager → Open Target → Auto Connect**. Artix-7 device එක detect වුණාම **Program Device**. File එක `uart_echo_top.bit` වෙන්න ඕන. සාමාන්‍යයෙන් `vivado_build/echo/echo.runs/impl_1/uart_echo_top.bit`.
3. PowerShell එකේ මේ command එක දෙන්න. `COM5` වෙනුවට ඔයාගේ අංකය.
   ```powershell
   py python/check_uart.py --port COM5
   ```
4. `b'A' -> b'B' OK`, `b'Z' -> b'[' OK`, `b'\xff' -> b'\x00' OK` සහ `UART verified` පේන්න ඕන. FPGA එකේ circuit එක received byte එකට 1ක් එකතු කරලා laptop එකටම එවනවා. මෙයින් data දෙපැත්තටම ගියා කියලා තහවුරු වෙනවා. **මේක photo test එක නෙවෙයි.**

**Access denied / port busy:** serial terminal එකක් හෝ වෙන Python script එකක් port එක open කරලා නම් close කරන්න. **Timeout:** COM number එක, echo bitstream එක සහ board power එක check කරන්න. **Hardware Manager device එක නොපෙන්වයි:** data cable සහ Vivado/Digilent cable drivers බලන්න. COM එක පෙනුණත් JTAG detect වීම වෙනම check එකක්.

## 5. Full project: මුලින් samples දෙකක්, පසුව phone photo එකක්

1. Echo project එක close කරන්න. `vivado_build/detector/detector.xpr` open කරන්න. Top = `nexys_top`. **Generate Bitstream**. Implementation එකෙන් පස්සේ timing report එකේ setup/hold checks pass වෙලාද හා critical DRC errors නැද්ද බලන්න. Hardware Manager භාවිත කරලා `nexys_top.bit` Program කරන්න.
2. **SW0, SW1, SW2 OFF** තියාගන්න. මුලින් custom reference එකක් load කරන්න එපා. Board එකේ built-in box reference එකෙන් පටන් ගන්න.
3. PowerShell:
   ```powershell
   py python/send_image.py --port COM5 sim/images/box_small.jpg sim/images/missing_side.jpg
   ```
   පළමු එකට `FPGA: PASS`, දෙවැනි එකට `FPGA: DEFECT` බලාපොරොත්තු වෙන්න. `model` line එක Python check එක. Demo එකේ වැදගත් `FPGA` line එක board එකෙන් ආපු result එක. Board නැත්නම් `--port COM5` වෙනුවට `--model-only` දාන්න; ඒකෙන් hardware test වෙන්නේ නෑ.
4. සුදු කොළයක තද පාට pen එකෙන් කොටුවක් අඳින්න. උඩින් කෙළින් photo එක අරගෙන shape එක මැද තියාගන්න. PowerShell එකෙන්:
   ```powershell
   py python/send_image.py --port COM5 "C:\hdl\photos\my-box.jpg"
   ```
   One side missing shape එකකුත් අලුතින් photo අරගෙන test කරන්න. Board එකට ආපහු program කරන්න එපා. Photo එක crop වෙලාද බලන්න අවශ්‍ය නම් `--save-preview` එකතු කර `_128.png` බලන්න.

## Viva එකට data flow

Python photo එක grayscale, square crop හා 128×128 resize කරනවා. UART හරහා ඒ pixel values FPGA එකට යනවා. FPGA එක **Sobel** භාවිත කරලා brightness වෙනස් වෙන edges හොයනවා. ඊට පස්සේ shape එක වටේ සීමාව අරගෙන ඒක එකම grid ප්‍රමාණයට normalize කරනවා. ඒ නිසා small, large සහ shifted box reference එකේ මුල් pixel positions එක්ක කෙළින්ම compare කරන්නේ නෑ. FPGA එක ඒ normalized shape එක reference එකත් එක්ක compare කරලා PASS/DEFECT දෙනවා. ලොකු rotation එකක් හෝ crop වුණු drawing එකක් අනිවාර්යයෙන් pass වෙනවා කියලා මේ design එක පොරොන්දු වෙන්නේ නෑ.

මුල් Claude teaching page එක `docs/index.html` දෙවරක් click කරලා offline open කරන්න පුළුවන්. Vivado setup හා UART check සඳහා මේ START_HERE guide එක භාවිත කරන්න.

## මේ copy එකේ verify කරපු දේ

Icarus Verilog simulation එකේ UART echo bytes තුනම හරි. Full detector එකට `box_small` සහ `missing_side` simulated UART හරහා යවලා FPGA design එකෙන් ලැබුණු PASS සහ DEFECT reports දෙකම Python model එක්ක ගැළපුණා. මේවා simulator results. Vivado bitstream/genuine board/phone photo test එක lab එකේ කරන්න ඕන.
