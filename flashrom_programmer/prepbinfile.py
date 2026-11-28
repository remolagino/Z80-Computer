# Ouvre un fichier en mode binaire pour écriture
with open("output.bin", "wb") as f:
    f.write(bytes(range(256)))  # Écrit les valeurs de 0x00 à 0xFF

print("Fichier 'output.bin' généré avec les valeurs 0x00 à 0xFF.")
