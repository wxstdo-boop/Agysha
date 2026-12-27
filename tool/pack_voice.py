"""Упаковка для одноразовой рабочей копии Android CI. Исходная модель в Git не меняется."""
from pathlib import Path
import lzma
import shutil
import sys


def pack(source, destination):
    destination = Path(destination)
    shutil.copytree(source, destination, dirs_exist_ok=True)
    model = destination / 'voice_a/tiny-voca/model.onnx'
    data = model.read_bytes()
    output = model.with_suffix('.planes.xz')
    # В каждом блоке группируем байты весов по позиции в 32-битном слове.
    # Порядок восстанавливает VoicePlanes до проверки SHA-256 исходной модели.
    with lzma.open(output, 'wb', preset=5) as stream:
        for i in range(0, len(data), 262144):
            block = data[i:i+262144]
            for j in range(4):
                stream.write(block[j::4])
    model.unlink()
    print(f'{len(data)} -> {output.stat().st_size}')


if __name__ == '__main__':
    pack('android/app/src/neuralVoice/assets', sys.argv[1])
