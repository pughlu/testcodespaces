# Converting minutes to seconds

## 01 · Read a duration

In `duration.py` change the calculation so it prints the duration in seconds. Run and Check both supply the sample input. In a terminal, type 7 when the program waits for input.

```python file=duration.py
minutes = int(input())
seconds = minutes
print(seconds, "seconds")
```

### Input

```text
7
```

### Expected output

```text
420 seconds
```

### Hint

Multiply the number of minutes by the number of seconds in one minute.

## 02 · Experiment

Try a value greater than one hour in `experiment.py`. This example has no fixed answer.

```python file=experiment.py
seconds = 3800
print(divmod(seconds, 60))
```
