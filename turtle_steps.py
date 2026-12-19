"""A grid turtle for the terminal. Coordinates start at (0, 0)."""
x = y = heading = 0
trail = {(x, y)}


def forward(distance):
    global x, y
    dx, dy = [(1, 0), (0, 1), (-1, 0), (0, -1)][heading]
    for _ in range(distance):
        x += dx
        y += dy
        trail.add((x, y))


def right():
    global heading
    heading = (heading + 1) % 4


def left():
    global heading
    heading = (heading - 1) % 4


def show():
    xs, ys = zip(*trail)
    for row in range(min(ys), max(ys) + 1):
        print(" ".join("*" if (col, row) in trail else " "
                       for col in range(min(xs), max(xs) + 1)))
    print(f"Finish at ({x}, {y}), facing", ["right", "down", "left", "up"][heading])


# Edit the loop below. Save before running.
distance = 6
for step in range(4):
    forward(distance)
    right()

show()
