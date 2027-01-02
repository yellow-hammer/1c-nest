"""Настройка кластера через RAC. Без shell, командная строка не журналируется."""
import os
import re
import subprocess
import sys
import tkinter as tk
from concurrent.futures import ThreadPoolExecutor
from tkinter import ttk, messagebox, simpledialog
from tkinter.scrolledtext import ScrolledText

SECTIONS = {
    "Кластеры": "cluster list", "Базы": "infobase summary list",
    "Сеансы": "session list", "Соединения": "connection list",
    "Процессы": "process list", "Серверы": "server list", "Блокировки": "lock list",
    "Менеджеры": "manager list", "Сервисы": "service list", "Профили": "profile list",
    "Администраторы кластера": "cluster admin list", "Администраторы агента": "agent admin list",
    "Счётчики": "counter list", "Ограничения": "limit list",
}
# Аргументы с @ берутся из выделенной записи. Остальные вводятся в форме.
ACTIONS = {
    "Кластеры": {
        "Добавить": ("cluster insert", "host port name"),
        "Переименовать": ("cluster update", "@cluster name"),
        "Удалить": ("cluster remove", "@cluster"),
    },
    "Базы": {
        "Свойства": ("infobase info", "@infobase"),
        "Подключить": ("infobase create", "name dbms db-server db-name db-user db-pwd"),
        "Создать": ("infobase create", "name dbms db-server db-name db-user db-pwd create-database"),
        "Описание": ("infobase update", "@infobase descr"),
        "Входы": ("infobase update", "@infobase sessions-deny denied-message"),
        "Задания": ("infobase update", "@infobase scheduled-jobs-deny"),
        "Отключить без удаления БД": ("infobase drop", "@infobase"),
    },
    "Сеансы": {
        "Прервать вызов": ("session interrupt-current-server-call", "@session"),
        "Завершить": ("session terminate", "@session"),
    },
    "Соединения": {"Разорвать": ("connection disconnect", "@process @connection")},
    "Процессы": {"Выключить": ("process turn-off", "@process")},
    "Серверы": {
        "Добавить": ("server insert", "agent-host agent-port name"),
        "Переименовать": ("server update", "@server name"),
        "Правила": ("rule list", "@server"), "Удалить": ("server remove", "@server"),
    },
}
for label, mode in (("кластера", "cluster"), ("агента", "agent")):
    ACTIONS["Администраторы " + label] = {
        "Добавить": (mode + " admin register", "name pwd auth"),
        "Удалить": (mode + " admin remove", "@name"),
    }
FIELDS = {
    "name": "Имя", "host": "Сервер", "port": "Порт", "agent-host": "Хост агента",
    "agent-port": "Порт агента", "dbms": "СУБД", "db-server": "Сервер СУБД",
    "db-name": "База данных", "db-user": "Пользователь СУБД", "db-pwd": "Пароль СУБД",
    "descr": "Описание", "sessions-deny": "Запретить входы (on/off)",
    "scheduled-jobs-deny": "Запретить задания (on/off)", "denied-message": "Сообщение",
    "pwd": "Пароль", "auth": "Аутентификация",
}
DEFAULTS = {"port": "1541", "agent-port": "1540", "dbms": "PostgreSQL", "auth": "pwd",
            "sessions-deny": "on", "scheduled-jobs-deny": "on"}
READ = set(SECTIONS.values()) | {"infobase info", "rule list"}
EXTRA = {
    "cluster update", "infobase update", "server update", "session terminate",
    "rule insert", "rule update", "rule remove", "rule apply",
    "profile update", "profile remove", "counter update", "counter remove", "counter clear",
    "limit update", "limit remove",
}
UUID = re.compile(r"[a-fA-F0-9]{8}(?:-[a-fA-F0-9]{4}){3}-[a-fA-F0-9]{12}")


def records(output):
    for block in re.split(r"\n\s*\n", output.strip()):
        record = dict(re.findall(r"^\s*([a-zA-Z0-9_-]+)[ \t]*:[ \t]*(.*)$", block, re.M))
        if record:
            yield {k: v.strip().strip('"') for k, v in record.items()}


def arguments(command, address, cluster, options, login, allow):
    if not re.fullmatch(r"[a-zA-Z0-9_][a-zA-Z0-9_.-]*:[0-9]{1,5}", address):
        raise ValueError("Укажите адрес RAS в формате сервер:порт")
    if command not in READ and not allow:
        raise ValueError("Изменения отключены")
    args = ["rac", *command.split()]
    scope = "cluster"
    if command.startswith("agent ") or command in ("cluster update", "cluster insert"):
        scope = "agent"
    if command != "cluster list" and not command.startswith("agent ") and command != "cluster insert":
        if not UUID.fullmatch(cluster):
            raise ValueError("Сначала выберите кластер")
        args.append("--cluster=" + cluster)
    elif command == "cluster list":
        scope = None
    if command in ("connection disconnect", "infobase info", "infobase update", "infobase drop"):
        scopes = [scope, "infobase"]
    else:
        scopes = [scope] if scope else []
    for key in scopes:
        user, password = login.get(key, ("", ""))
        if user:
            args.extend([f"--{key}-user={user}", f"--{key}-pwd={password}"])
    for key, value in options.items():
        if not re.fullmatch("[a-z][a-z0-9-]*", key) or key in ("drop-database", "clear-database"):
            raise ValueError("Недопустимый параметр")
        if key == "cluster":
            if value != cluster:
                raise ValueError("Выберите кластер в верхней панели")
            continue
        args.append("--" + key + ("" if value is None else "=" + value))
    return args + [address]


def run(args):
    try:
        proc = subprocess.run(args, capture_output=True, text=True, timeout=90, check=False)
    except subprocess.TimeoutExpired:
        raise ValueError("Истекло время ожидания. Обновите список перед повтором.") from None
    output = proc.stdout + proc.stderr
    for part in args:
        if "-pwd=" in part or part.startswith("--pwd="):
            value = part.split("=", 1)[1]
            if value:
                output = output.replace(value, "***")
    if proc.returncode:
        raise ValueError(output.strip() or f"Код RAC {proc.returncode}")
    return output


class Console:
    def __init__(self, root, allow):
        self.root, self.allow, self.login, self.rows = root, allow, {}, []
        self.pool = ThreadPoolExecutor(max_workers=1)
        root.title("1c-nest   /   Администрирование 1С" if allow else "1c-nest   /   Монитор 1С")
        root.geometry("1220x740")
        style = ttk.Style()
        style.theme_use("clam")
        style.configure("Treeview", rowheight=27, font=("DejaVu Sans", 10))
        bar = ttk.Frame(root, padding=10)
        bar.pack(fill="x")
        ttk.Label(bar, text="RAS").pack(side="left")
        self.endpoint = ttk.Entry(bar, width=23)
        self.endpoint.insert(0, os.getenv("RAS_ADDRESS", "cluster:1545"))
        self.endpoint.pack(side="left", padx=8)
        self.cluster = ttk.Combobox(bar, state="readonly", width=39)
        self.cluster.pack(side="left")
        self.section = ttk.Combobox(bar, state="readonly", width=26, values=list(SECTIONS))
        self.section.current(0)
        self.section.pack(side="left", padx=8)
        self.section.bind("<<ComboboxSelected>>", self.refresh)
        self.cluster.bind("<<ComboboxSelected>>", self.refresh)
        ttk.Button(bar, text="Вход", command=self.credentials).pack(side="left")
        self.refresh_btn = ttk.Button(bar, text="Обновить", command=self.refresh)
        self.refresh_btn.pack(side="right")
        self.actions = ttk.Frame(root, padding=6)
        self.actions.pack(fill="x")
        split = ttk.Panedwindow(root, orient="vertical")
        split.pack(expand=True, fill="both", padx=10)
        frame = ttk.Frame(split)
        self.table = ttk.Treeview(frame, show="headings", selectmode="browse")
        for orient, side, fill in (("horizontal", "bottom", "x"), ("vertical", "right", "y")):
            axis = fill + "view"
            scroll = ttk.Scrollbar(frame, orient=orient, command=getattr(self.table, axis))
            scroll.pack(side=side, fill=fill)
            self.table.configure(**{fill + "scrollcommand": scroll.set})
        self.table.pack(expand=True, fill="both")
        self.table.bind("<<TreeviewSelect>>", self.details)
        self.output = ScrolledText(split, height=10, wrap="word", padx=12, pady=10,
                                   font=("DejaVu Sans Mono", 10), bg="#142633", fg="#e1f3fc")
        split.add(frame, weight=3)
        split.add(self.output, weight=1)
        self.state = ttk.Label(root, padding=8)
        self.state.pack(fill="x")
        self.busy = False
        self.endpoint.bind("<KeyRelease>", self.reset)
        self.connected = None

    def reset(self, event=None):
        self.connected = None
        self.login.clear()
        self.cluster.set("")
        self.cluster.configure(values=())
        self.section.current(0)
        self.table.delete(*self.table.get_children())

    def credentials(self):
        if self.busy:
            return
        dialog = tk.Toplevel(self.root)
        dialog.title("Аутентификация RAC")
        dialog.transient(self.root)
        entries = {}
        for i, (scope, title) in enumerate((("agent", "Агент"), ("cluster", "Кластер"), ("infobase", "База"))):
            ttk.Label(dialog, text=title, padding=8).grid(row=i, column=0)
            fields = []
            for j in range(2):
                field = ttk.Entry(dialog, show="*" if j else "")
                field.grid(row=i, column=j+1, padx=4)
                fields.append(field)
            entries[scope] = fields
        def save():
            self.login = {k: tuple(e.get() for e in pair) for k, pair in entries.items()}
            self.connected = self.endpoint.get()
            dialog.destroy()
            self.refresh()
        ttk.Button(dialog, text="Применить", command=save).grid(row=4, column=2, pady=8)
        dialog.grab_set()

    def details(self, event=None):
        if self.table.selection():
            row = self.rows[int(self.table.selection()[0])]
            if self.section.get() == "Кластеры" and UUID.fullmatch(row.get("cluster", "")):
                self.cluster.set(row["cluster"])
            self.show("\n".join(f"{key}  =  {val}" for key, val in row.items()))

    def show(self, text):
        self.output.delete("1.0", "end")
        self.output.insert("1.0", text)

    def refresh(self, event=None):
        if self.busy:
            return
        if self.connected != self.endpoint.get():
            self.reset()
            self.connected = self.endpoint.get()
        section = self.section.get()
        for button in self.actions.winfo_children():
            button.destroy()
        for caption, (cmd, params) in ACTIONS.get(section, {}).items():
            if self.allow or cmd in READ:
                ttk.Button(self.actions, text=caption,
                           command=lambda c=cmd, p=params: self.edit(c, p)).pack(side="left", padx=2)
        if self.allow:
            ttk.Button(self.actions, text="Другие команды", command=self.extra).pack(side="right")
        self.table.delete(*self.table.get_children())
        self.execute(SECTIONS[section], {}, True)

    def edit(self, command, fields):
        if self.busy:
            return
        row = self.rows[int(self.table.selection()[0])] if self.table.selection() else {}
        options = {}
        for key in fields.split():
            if key.startswith("@"):
                name = key[1:]
                if not row.get(name):
                    self.show("Сначала выберите строку")
                    return
                options[name] = row[name]
            elif key == "create-database":
                options[key] = None
            else:
                value = simpledialog.askstring(command, FIELDS[key], parent=self.root,
                                               initialvalue=DEFAULTS.get(key, ""),
                                               show="*" if key.endswith("pwd") else "")
                if value is None:
                    return
                options[key] = value
        self.execute(command, options)

    def extra(self):
        if self.busy:
            return
        box = tk.Toplevel(self.root)
        box.title("Дополнительные команды RAC")
        command = ttk.Combobox(box, values=sorted(EXTRA), state="readonly", width=45)
        command.pack(padx=10, pady=8)
        command.current(0)
        ttk.Label(box, text="Параметры без --, по одному на строку. Например name=demo").pack(padx=10)
        area = ScrolledText(box, width=70, height=10)
        area.pack(padx=10, pady=8)
        def apply():
            options = {}
            for line in area.get("1.0", "end").splitlines():
                if line.strip():
                    key, sep, value = line.strip().partition("=")
                    if "pwd" in key:
                        messagebox.showwarning("RAC", "Для паролей используйте кнопку «Вход»", parent=box)
                        return
                    options[key] = value if sep else None
            cmd = command.get()
            box.destroy()
            self.execute(cmd, options)
        def help_for_mode():
            info = tk.Toplevel(box)
            info.title("Справка RAC")
            text = ScrolledText(info, width=92, height=28)
            text.pack(expand=True, fill="both")
            text.insert("1.0", run(["rac", "help", command.get().split()[0]]))
            text.configure(state="disabled")
        ttk.Button(box, text="Справка RAC", command=help_for_mode).pack(side="left")
        ttk.Button(box, text="Продолжить", command=apply).pack(side="right")
        box.grab_set()

    def execute(self, cmd, options, listing=False):
        if self.connected != self.endpoint.get():
            self.refresh()
            return
        try:
            args = arguments(cmd, self.endpoint.get(), self.cluster.get(), options, self.login, self.allow)
        except ValueError as exc:
            self.show(str(exc))
            return
        if cmd not in READ:
            description = " ".join(a for a in args if "pwd=" not in a)
            if not messagebox.askyesno("Подтверждение изменений", description, default="no", parent=self.root):
                return
        self.busy = True
        self.refresh_btn.configure(state="disabled")
        for control in (self.endpoint, self.cluster, self.section):
            control.configure(state="disabled")
        self.state.configure(text="Запрос к RAS…")
        task = self.pool.submit(run, args)
        self.root.after(70, self.finish, task, listing, cmd)

    def finish(self, task, listing, cmd):
        if not task.done():
            self.root.after(70, self.finish, task, listing, cmd)
            return
        self.busy = False
        self.endpoint.configure(state="normal")
        self.refresh_btn.configure(state="normal")
        for control in (self.cluster, self.section):
            control.configure(state="readonly")
        try:
            output = task.result()
        except (ValueError, OSError) as exc:
            self.show(str(exc))
            self.state.configure(text="RAC вернул ошибку")
            return
        self.show(output or "Выполнено")
        if not listing:
            self.state.configure(text="Выполнено")
            if cmd not in READ:
                self.refresh()
            return
        self.rows = list(records(output))
        if self.section.get() == "Кластеры":
            values = [r["cluster"] for r in self.rows if UUID.fullmatch(r.get("cluster", ""))]
            self.cluster.configure(values=values)
            if self.cluster.get() not in values:
                self.cluster.set(values[0] if values else "")
        cols = list(dict.fromkeys(k for r in self.rows for k in r))
        cols.sort(key=lambda k: k not in ("name", "user-name", "host", "app-id", "started-at"))
        self.table.configure(columns=cols)
        for k in cols:
            self.table.heading(k, text=k)
            self.table.column(k, width=320 if UUID.fullmatch(self.rows[0].get(k, "")) else 160, stretch=False)
        for i, row in enumerate(self.rows):
            self.table.insert("", "end", iid=str(i), values=[row.get(k, "") for k in cols])
        self.state.configure(text=f"{self.section.get()}   /   Записей {len(self.rows)}")


if __name__ == "__main__":
    window = tk.Tk()
    admin = os.getenv("RAC_ALLOW_CHANGES", "0") == "1"
    console = Console(window, admin)
    if "--check" in sys.argv:
        window.update()
        window.destroy()
        print("RAC GUI OK")
    else:
        console.refresh()
        window.mainloop()
