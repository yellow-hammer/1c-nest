"""Просмотр кластера без передачи команд пользователя в оболочку."""
import os
import re
import subprocess
import sys
import tkinter as tk
from concurrent.futures import ThreadPoolExecutor
from tkinter import ttk
from tkinter.scrolledtext import ScrolledText

QUERIES = {
    "Кластеры": ["cluster", "list"],
    "Базы": ["infobase", "summary", "list"],
    "Сеансы": ["session", "list"],
    "Соединения": ["connection", "list"],
    "Процессы": ["process", "list"],
    "Серверы": ["server", "list"],
    "Блокировки": ["lock", "list"],
}


def query(section, address, cluster_id):
    if not re.fullmatch(r"[a-zA-Z0-9_][a-zA-Z0-9_.-]*:[0-9]{1,5}", address):
        raise ValueError("Укажите адрес RAS в формате сервер:порт")
    args = ["rac", *QUERIES[section]]
    if section != "Кластеры":
        if not cluster_id:
            raise ValueError("Сначала получите список кластеров и выберите кластер")
        args += ["--cluster=" + cluster_id]
    result = subprocess.run([*args, address], timeout=20, text=True,
                            stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    if result.returncode:
        raise ValueError(result.stdout)
    return result.stdout


def main():
    window = tk.Tk()
    window.title("1c-nest  ·  Монитор кластера 1С")
    window.geometry("1100x680")
    bar = ttk.Frame(window, padding=12)
    bar.pack(fill="x")
    ttk.Label(bar, text="RAS").pack(side="left")
    endpoint = ttk.Entry(bar, width=25)
    endpoint.insert(0, os.getenv("RAS_ADDRESS", "cluster:1545"))
    endpoint.pack(side="left", padx=8)
    clusters = ttk.Combobox(bar, state="readonly", width=39)
    clusters.pack(side="left", padx=8)
    view = ttk.Combobox(bar, state="readonly", values=list(QUERIES), width=15)
    view.current(0)
    view.pack(side="left", padx=8)
    output = ScrolledText(window, wrap="none", padx=12, pady=10,
                          font=("DejaVu Sans Mono", 11), bg="#142633", fg="#e1f3fc")
    output.pack(expand=True, fill="both")
    pool = ThreadPoolExecutor(max_workers=1)

    def done(future, section):
        if not future.done():
            window.after(100, done, future, section)
            return
        refresh.configure(state="normal")
        output.delete("1.0", "end")
        try:
            text = future.result()
        except (ValueError, OSError, subprocess.TimeoutExpired) as exc:
            text = str(exc)
        if section == "Кластеры":
            ids = re.findall(r"(?m)^cluster\s*:\s*([0-9a-fA-F-]{36})", text)
            clusters.configure(values=ids)
            clusters.set(ids[0] if ids else "")
        output.insert("end", text or "Нет записей")

    def load():
        refresh.configure(state="disabled")
        output.delete("1.0", "end")
        output.insert("end", "Запрос к RAS…")
        task = pool.submit(query, view.get(), endpoint.get(), clusters.get())
        window.after(100, done, task, view.get())

    refresh = ttk.Button(bar, text="Обновить", command=load)
    refresh.pack(side="right")
    if "--check" in sys.argv:
        window.update()
        window.destroy()
        print("RAC GUI OK")
        return
    load()
    window.mainloop()


if __name__ == "__main__":
    main()
