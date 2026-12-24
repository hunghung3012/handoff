"""F1 [5]: lập và dời lịch thi công theo ngày, không đọc DB hay tính lại khối lượng."""

from datetime import date, timedelta
from decimal import Decimal, localcontext
from math import lcm
from typing import Annotated, Literal, Self

from pydantic import BaseModel, ConfigDict, Field, StrictBool, model_validator

from .catalog import TradeOrder, WorkItem

MAX_TASKS = 200
MAX_DAYS = 3650
Workers = Annotated[int, Field(strict=True, ge=1, le=100)]
Days = Annotated[int, Field(strict=True, ge=1, le=MAX_DAYS)]
Ref = Annotated[str, Field(min_length=1, max_length=160)]
DayKind = Literal["work", "wait"]


class ScheduleInput(BaseModel):
    """F1 [5]: báo lỗi nếu gateway gửi nhầm tên trường."""

    model_config = ConfigDict(extra="forbid", str_strip_whitespace=True)


class Labor(ScheduleInput):
    """F1 [5]: gateway có thể bỏ kind khi đã lọc riêng tài nguyên nhân công."""

    # Chấp nhận nguyên ResourceLine, bỏ các trường giá và nguồn giá.
    model_config = ConfigDict(extra="ignore")

    kind: str = "labor"
    quantity: Decimal = Field(ge=0, le=1_000_000, max_digits=20, decimal_places=12)
    unit: str = Field(max_length=64)


class PlanLine(ScheduleInput):
    """F1 [5]: dòng dự toán giữ chỉ số gốc, có thể đổi riêng số ngày hoặc số thợ."""

    index: int = Field(strict=True, ge=0)
    norm_code: str = Field(min_length=1, max_length=100)
    labor: list[Labor] = Field(default_factory=list, max_length=200)
    days: Days | None = None
    workers: Workers | None = None

    @property
    def ref(self) -> str:
        return f"line:{self.index}"

    def labor_cong(self) -> Decimal:
        """F1 [5]: quantity đã nhân với khối lượng của dòng ở bước dự toán."""
        return sum(
            (
                r.quantity
                for r in self.labor
                if r.kind == "labor" and r.unit.casefold() in ("công", "cong")
            ),
            Decimal(0),
        )


class FreeTask(ScheduleInput):
    """F1 [5]: việc thợ tự thêm, không có giá trị dự toán."""

    id: str = Field(min_length=1, max_length=128)
    name: str = Field(min_length=1, max_length=300)
    days: Days
    kind: DayKind

    @property
    def ref(self) -> str:
        return f"free:{self.id}"


class PlanRequest(ScheduleInput):
    """F1 [5]: order nếu có phải là hoán vị của toàn bộ các ref."""

    start_date: date
    workers: Workers
    work_sunday: StrictBool = False
    lines: list[PlanLine] = Field(max_length=MAX_TASKS)
    free_tasks: list[FreeTask] = Field(default_factory=list, max_length=MAX_TASKS)
    order: list[Ref] | None = Field(default=None, max_length=MAX_TASKS)

    @model_validator(mode="after")
    def validate_refs(self) -> Self:
        refs = [item.ref for item in (*self.lines, *self.free_tasks)]
        if not 1 <= len(refs) <= MAX_TASKS:
            raise ValueError(f"Lịch cần từ 1 đến {MAX_TASKS} việc")
        if len(set(refs)) != len(refs):
            raise ValueError("Trùng chỉ số dòng hoặc id việc tự thêm")
        if self.order is not None and sorted(self.order) != sorted(refs):
            raise ValueError("order phải chứa mỗi ref đúng một lần")
        return self


class TaskDates(BaseModel):
    """F1 [5]: cả hai mốc đều thuộc thanh công việc."""

    ref: str
    start: date
    end: date


class PlannedTask(TaskDates):
    """F1 [5]: số ngày của thanh và nguồn gợi ý thời lượng."""

    work_days: int
    labor_cong: Decimal | None
    basis: Literal["norm", "default", "manual"]


class PlanResponse(BaseModel):
    """F1 [5]: lịch nháp theo trình tự thực hiện."""

    tasks: list[PlannedTask]
    end_date: date


class ShiftTask(ScheduleInput):
    """F1 [5]: dùng ngày cũ và mức hoàn thành hiện tại do gateway cung cấp."""

    ref: Ref
    start: date
    end: date
    kind: DayKind = "work"
    done: StrictBool = False
    percent: Decimal = Field(default=Decimal(0), ge=0, le=100)

    @model_validator(mode="after")
    def validate_dates(self) -> Self:
        if self.end < self.start:
            raise ValueError("Ngày kết thúc phải từ ngày bắt đầu trở đi")
        return self


class ShiftRequest(ScheduleInput):
    """F1 [5]: changed_ref trỏ tới thanh trước khi kéo, new_end là ngày kết thúc mới."""

    tasks: list[ShiftTask] = Field(min_length=1, max_length=MAX_TASKS)
    changed_ref: Ref
    new_end: date
    work_sunday: StrictBool = False

    @model_validator(mode="after")
    def validate_refs(self) -> Self:
        refs = {task.ref for task in self.tasks}
        if len(refs) != len(self.tasks) or self.changed_ref not in refs:
            raise ValueError("Trùng ref hoặc thiếu việc vừa đổi")
        return self


class ShiftResponse(BaseModel):
    """F1 [5]: chỉ các thanh cần dời theo, không gồm chính thanh vừa kéo."""

    tasks: list[TaskDates]


def _advance(day: date, count: int, work_sunday: bool) -> date:
    """F1 [5]: tiến count ngày làm sau day, không lặp qua từng ngày trong lịch."""
    if not work_sunday:
        if day.weekday() == 6:
            # Với mốc Chủ nhật, thứ Hai là ngày làm đầu tiên sau mốc.
            day += timedelta(days=1)
            count = max(count - 1, 0)
        count += (day.weekday() + count) // 6
    return day + timedelta(days=count)


def _work_number(day: date, work_sunday: bool) -> int:
    """F1 [5]: số ngày làm tới hết day. Ngày thứ nhất của lịch Python là thứ Hai."""
    n = day.toordinal()
    return n if work_sunday else n - n // 7


def plan(req: PlanRequest, items: dict[str, WorkItem], trades: TradeOrder) -> PlanResponse:
    """F1 [5]: cộng dồn phần ngày trong cùng bước, chỉ làm tròn khi đặt hai mép thanh."""
    steps = {}
    for line in req.lines:
        item = items.get(line.norm_code)
        steps[line.ref] = trades.step(line.norm_code, item.group if item else None)

    if req.order is None:
        lines = sorted(req.lines, key=lambda line: (steps[line.ref], line.index))
        ordered = [*lines, *req.free_tasks]
    else:
        by_ref = {t.ref: t for t in (*req.lines, *req.free_tasks)}
        ordered = [by_ref[ref] for ref in req.order]

    # Quy cùng mẫu số theo cỡ đội để 1/3 + 1/3 + 1/3 bằng đúng một ngày,
    # kể cả khi thợ đổi số người giữa các dòng. Không làm tròn từng phép chia.
    scale = lcm(req.workers, *(line.workers or req.workers for line in req.lines))
    tasks: list[PlannedTask] = []
    previous_step = None
    used = Decimal(0)
    with localcontext() as ctx:
        ctx.prec = len(str(scale)) + 28
        for task in ordered:
            labor = task.labor_cong() if isinstance(task, PlanLine) else None
            wait = isinstance(task, FreeTask) and task.kind == "wait"
            step = steps[task.ref] if labor and not task.days else None
            if step is None or step != previous_step:
                used = Decimal(0)
            previous_step = step

            start = req.start_date
            if tasks:
                start = tasks[-1].end if used else tasks[-1].end + timedelta(days=1)
            if not wait:
                start = _advance(start, 0, req.work_sunday)

            if isinstance(task, PlanLine) and labor and task.days is None:
                effort = labor * (scale // (task.workers or req.workers))
                whole, used = divmod(used + effort, scale)
                days = int(whole) + bool(used)
                if days > MAX_DAYS:
                    raise ValueError(f"{task.ref} vượt quá {MAX_DAYS} ngày")
                basis = "norm"
            else:
                days = task.days or 1
                basis = "manual" if task.days else "default"
            end = _advance(start, days - 1, req.work_sunday or wait)
            tasks.append(
                PlannedTask(
                    ref=task.ref,
                    start=start,
                    end=end,
                    work_days=days,
                    labor_cong=labor,
                    basis=basis,
                )
            )
    return PlanResponse(tasks=tasks, end_date=tasks[-1].end)


def shift(req: ShiftRequest) -> ShiftResponse:
    """F1 [5]: chỉ dời việc sau mốc cũ, chưa xong, theo độ trễ tính bằng ngày làm."""
    old_end = next(t.end for t in req.tasks if t.ref == req.changed_ref)
    delay = _work_number(req.new_end, req.work_sunday) - _work_number(old_end, req.work_sunday)
    moved = []
    if delay > 0:
        for task in req.tasks:
            # Việc cùng bước có thể bắt đầu đúng ngày việc trước xong (dùng nốt phần ngày còn lại): vẫn là việc nối sau.
            follows = task.start > old_end or (task.start == old_end and task.end > old_end)
            if not follows or task.done or task.percent == 100:
                continue
            start = _advance(task.start, delay, req.work_sunday)
            if task.kind == "wait":
                end = start + (task.end - task.start)
            else:
                end = _advance(task.end, delay, req.work_sunday)
            moved.append(TaskDates(ref=task.ref, start=start, end=end))
    return ShiftResponse(tasks=moved)
