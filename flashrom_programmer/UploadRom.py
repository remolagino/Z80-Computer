import serial
import time
import sys  # Importer sys pour récupérer les arguments

# Vérifier si un argument est fourni
if len(sys.argv) < 2:
    print("Usage: python uploadrom.py <nom_du_fichier>")
    sys.exit(1)
    
filename = sys.argv[1]  # Récupérer le nom du fichier

print(f"Chargement du fichier : {filename}")

    
# Open serial port (adjust COM port for Windows or /dev/ttyUSBx for Linux/Mac)
ser = serial.Serial('COM3', 9600, timeout=1)  # Change COM3 to your port
time.sleep(2)  # Wait for the Arduino to reset

def read_arduino_feedback():
    """Lit et affiche les messages envoyés par l'Arduino"""
    while ser.in_waiting > 0:  # Vérifie s'il y a des données à lire
        line = ser.readline().decode('utf-8').strip()
        if line:
            print(f"Arduino-> {line}")


# Open the file in binary mode
with open(filename, "rb") as f:
    data = f.read()

# Convertir la taille en hexadécimal
hex_size = f"{len(data):X}"  # Taille en HEX sans préfixe 0x
hex_size_bytes = (hex_size + "\n").encode()  # Convertir en bytes
print(f"Taille du fichier : {hex_size} - " + str(len(data)))


# Send file size first
ser.write(b't')
ser.write(hex_size_bytes)  # Send  bytes for file size
#ser.write(b'\n')

# Attendre la réponse de l'Arduino avant d'envoyer les données
time.sleep(0.1)
read_arduino_feedback()  # Lire les messages avant l'envoi du fichier

# Send the file in chunks
chunk_size = 64  # Adjust depending on buffer size
for i in range(0, len(data), chunk_size):
    ser.write(data[i:i+chunk_size])
    time.sleep(0.05)  # Give Arduino time to process
    read_arduino_feedback()  # Lire les messages au fur et à mesure

print("File sent successfully!")
read_arduino_feedback()  # Lire dernier message

ser.close()