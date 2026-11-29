import serial
import shutil
import time
from pathlib import Path
from datetime import datetime

comport = input("Entrez le port COM (par exemple COM6 ou /dev/ttyUSB1) : ")

ser = serial.Serial(comport, 57600, timeout=1)

def send_line(line):
    print(f"Sent -> {line}")
    ser.write((line + "\r\n").encode('iso8859_15'))
    time.sleep(0.002)

def send_eot():
    time.sleep(0.01)
    ser.write(b'\x04')
    time.sleep(0.01)
    print("EOT")
    
def send_ack():
    time.sleep(0.01)
    ser.write(b'\x06')
    time.sleep(0.01)
    print("ACK")

def send_Nack():
    time.sleep(0.01)
    print("NACK")
    ser.write(b'\x15')
    time.sleep(0.01)

    
def main():
    global ser
    dir = Path.cwd()
    print(dir)

    while True:
        try:
            line = ser.readline().decode('iso8859_15', errors='replace').strip()
        except serial.SerialException as e:
            print(f"\nSerial disconnected ({e}). Waiting for {comport} to reconnect...")
            try:
                ser.close()
            except Exception:
                pass
            while True:
                time.sleep(1.0)
                try:
                    ser = serial.Serial(comport, 57600, timeout=1)
                    print(f"Reconnected to {comport}!")
                    break
                except serial.SerialException:
                    pass
            continue
        if not line:
            continue
        print(f"Received -> {line}")
        cmd, _, arg = line.partition(" ")
        arg = arg.strip()
        if cmd == "ls":
            ls(dir, arg)
        elif cmd == "cd":
            dir = cd (dir, arg)
        elif cmd == "cat":
            cat (dir, arg)
        elif cmd == "run":
            run (dir, arg)
        elif cmd == "cwd":
            send_line(f"Répertoire courant : {dir.as_posix()}")
        elif cmd == "setclk":
            set_clk()
        elif cmd == "cp":
            cp(dir, arg)
        elif cmd == "get":
            get_file(dir, arg)
            continue  # get_file sends its own EOT
        elif cmd == "put":
            put_file(dir, arg)
            continue  # put_file sends its own EOT
        else:
            send_Nack()
            send_line(f"Commande inconnue : {cmd}")
        send_eot()
        # Ajoute "load", "save", etc. ici

def set_clk():
    
    send_ack()

    now = datetime.now()
    print(f"Setting clock to {now}")
    # Le DS3231 utilise :
    # 0: Secondes, 1: Minutes, 2: Heures, 3: Jour de la semaine, 
    # 4: Date (jour), 5: Mois, 6: Année (2 chiffres)
    
    # Note : now.weekday() donne 0 pour Lundi, le DS3231 attend souvent 1 pour Dimanche ou Lundi
    # Ici, on utilise 1-7 (Lundi=1)
    dow = now.isoweekday() 
    
    data = [
        dec_to_bcd(now.second),
        dec_to_bcd(now.minute),
        dec_to_bcd(now.hour),
        dec_to_bcd(dow),
        dec_to_bcd(now.day),
        dec_to_bcd(now.month),
        dec_to_bcd(now.year % 100) # Année sur 2 chiffres
    ]

    for i in range(0, len(data)): #, chunk_size):
        val_int = data[i]
        b = val_int.to_bytes(1, 'big', signed=False)
        print (f"Sent BCD {i}: {val_int:02X}")
        ser.write(b)
        ser.flush()
        time.sleep(0.002)

    return data

def dec_to_bcd(val):
    """Convertit un nombre décimal en BCD."""
    return (((val // 10) << 4) | (val % 10))


def cat(dir, arg):
    file = Path(dir, arg)
    print(f"Dir : {dir} - Arg : {arg}")
    if not file.is_file():
        send_line(f"{arg} n'est pas un fichier")
        return
    with open(file, "rb") as f:
        data = f.read()
        chunk_size = 1  # Adjust depending on buffer size
        for i in range(0, len(data), chunk_size):
            ser.write(data[i:i+chunk_size])
            ser.flush()
            time.sleep(0.002)


def run(dir,arg):
    if not arg.endswith(".bin"):
        arg=arg+".bin"
    file= Path(dir, arg)

    if not file.is_file():
        send_Nack()
        time.sleep(0.001)
        send_line(f"{arg} n'est pas un fichier")
        return
    send_ack()
    size = file.stat().st_size
    print(f"Dir : {dir} - Arg : {arg} - Size : {size:04X}")
    ser.write(size.to_bytes(2, 'big'))
    with open(file, "rb") as f:
        data = f.read()
        print(f"Data size: {len(data):04X} bytes")
        chunk_size = 1  # Adjust depending on buffer size
        for i in range(0, len(data)): #, chunk_size):
            ser.write(data[i:i+chunk_size])
            ser.flush()
            time.sleep(0.002)

def cd(dir, arg):
    tmpDir = Path(dir, arg)
    if not tmpDir.is_dir():
        send_line("Chemin Introuvable")
        return dir
    send_line(tmpDir.resolve().as_posix())
    return tmpDir.resolve()

def ls(dir, arg):
    tmpDir = Path(dir, arg)
    if not tmpDir.is_dir():
        send_line("Not a directory")
        return
    dir = tmpDir
    send_line(f"Répertoire de {dir.as_posix()}")
    for entry in dir.iterdir():
        if entry.is_dir():
            send_line(f"<DIR>\t\t{entry.name}")
        elif entry.is_file():
            send_line(f"{entry.stat().st_size:>12}\t{entry.name}")
        else:
            send_line(f"<OTH>\t\t{entry.name}")
    return


def cp(dir, arg):
    parts = arg.split()
    if len(parts) < 2:
        send_line("Usage: cp <src> <dst>")
        return
    src = Path(dir, parts[0])
    dst = Path(dir, parts[1])
    if not src.is_file():
        send_line(f"Not Found : {parts[0]}")
        return
    if dst.is_dir():
        dst = dst / src.name
    if src.resolve() == dst.resolve():
        send_line("Same file")
        return
    try:
        shutil.copy2(src, dst)
        send_line("OK")
    except Exception as e:
        send_line(f"Copy error: {e}")


def get_file(dir, arg):
    """Stream a file from PC (A:) to Z80 in 512-byte ACK-paced chunks."""
    file_path = Path(dir, arg)
    if not file_path.is_file():
        send_Nack()
        send_line(f"Not Found : {arg}")
        send_eot()
        return

    size = file_path.stat().st_size
    print(f"GET {file_path} ({size} bytes)")
    send_ack()
    ser.write(size.to_bytes(4, 'little'))
    ser.flush()

    with open(file_path, "rb") as f:
        remaining = size
        sent = 0
        while remaining > 0:
            # Wait up to 15s for Z80 ACK (SD cluster allocation/write can take >1s)
            ack = b''
            deadline = time.time() + 15.0
            while not ack and time.time() < deadline:
                ack = ser.read(1)
            if ack != b'\x06':
                print(f"GET aborted at {sent}/{size} bytes (expected ACK, got {ack!r})")
                send_eot()
                return
            chunk = f.read(min(remaining, 512))
            if not chunk:
                break
            ser.write(chunk)
            ser.flush()
            remaining -= len(chunk)
            sent += len(chunk)

    send_eot()
    print(f"GET complete ({sent} bytes)")


def put_file(dir, arg):
    """Receive a file from Z80 to PC (A:) in 512-byte ACK-paced chunks."""
    parts = arg.split()
    if len(parts) < 2:
        send_Nack()
        send_line("Usage: put <dst> <hex_size>")
        send_eot()
        return
    dst_name = parts[0]
    try:
        size = int(parts[1], 16)
    except ValueError:
        send_Nack()
        send_line("Invalid size")
        send_eot()
        return

    file_path = Path(dir, dst_name)
    if file_path.is_dir():
        send_Nack()
        send_line("Is a directory")
        send_eot()
        return

    try:
        f = open(file_path, "wb")
    except Exception as e:
        send_Nack()
        send_line(f"Open error: {e}")
        send_eot()
        return

    print(f"PUT {file_path} ({size} bytes)")
    send_ack()
    remaining = size
    try:
        while remaining > 0:
            want = min(remaining, 512)
            buf = bytearray()
            deadline = time.time() + 10.0
            while len(buf) < want and time.time() < deadline:
                data = ser.read(want - len(buf))
                if data:
                    buf.extend(data)
            if len(buf) < want:
                print(f"PUT timeout ({len(buf)}/{want})")
                send_Nack()
                send_eot()
                return
            f.write(buf)
            remaining -= want
            send_ack()
    finally:
        f.close()

    send_eot()
    print("PUT complete")

if __name__ == "__main__":
    main()