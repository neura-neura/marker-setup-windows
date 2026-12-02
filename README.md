# Marker Setup for Windows

This installer prepares Marker and Surya for local PDF OCR on 64-bit Windows. It adds a **Marker PDF** shortcut to the desktop and Start menu.

1. Download [Marker-Setup.cmd](https://github.com/neura-neura/marker-setup-windows/releases/latest/download/Marker-Setup.cmd) and double-click it.
2. Choose **Install or repair Marker**. The first run downloads the runtime and OCR models.
3. Open **Marker PDF**. Drop a PDF into the viewer, wait for conversion, and choose **Download full Markdown (.md)**.

The installer uses a compatible NVIDIA GPU when available and falls back to CPU. Windows may ask for administrator approval if the Visual C++ runtime is missing.

The English setup menu also checks, starts, or installs Ollama. The check reports the local API version and installed and loaded models. Marker uses Surya for OCR and can run independently of Ollama. [Marker](https://github.com/datalab-to/marker) · [Ollama for Windows](https://docs.ollama.com/windows)
