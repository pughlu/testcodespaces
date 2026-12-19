# Counting with Python

Predict what each loop will print. Then try it and compare your prediction with the result.

> Choose Create or open above a code block. Edit the Python file beside this guide, save it and select Check. Without Workshop Lens, copy the code into the named file and run it with Python 3.

## 01 · Where does counting start?

Make `counting.py` print one number per line, from 1 through 5. Change only the arguments to `range`.

```python file=counting.py
for number in range(5):
    print(number)
```

### Expected output

```text
1
2
3
4
5
```

### Hint

The first argument sets the starting number. The second is where Python stops, just before printing it.

## 02 · Count down to launch

In `launch.py`, change the loop so the numbers get smaller. Leave the final print outside the loop.

```python file=launch.py
for seconds in range(3):
    print(seconds)
print("Lift off!")
```

### Expected output

    3
    2
    1
    Lift off!

### Hint

The third argument to range is the step. Try a negative step.

## 03 · Explain your change

Complete the sentences in `reflection.txt`. Use an example from one of your loops.

```text file=reflection.txt
The last number printed is different from the stop value because ...
If I changed the step to -2, I would expect ...
```
