# Workshop 7 · Draw a square

Open turtle_steps.py beside this guide. In the Explorer, right-click the Python file and choose Open to the Side.

## 1 · Predict the path

Find the loop near the bottom of the file. The turtle starts facing right. Each time through the loop it moves six squares and turns right.

Where will it finish after two moves? Sketch your prediction, then run this in the terminal.

    python3 turtle_steps.py

Each star marks a point the turtle visited. The final line tells you where it stopped and which way it faces.

## 2 · Close the square

Change the number in range(2) so the turtle returns to its starting point. Save your file and run it again. Press the up arrow in the terminal to recall the last command.

Compare your drawing with this one.

    * * * * * * *
    *           *
    *           *
    *           *
    *           *
    *           *
    * * * * * * *

What happens if you repeat the loop one more time? Check the final position as well as the picture.

## 3 · Make a staircase

Set distance to 2 and use range(6). Replace the right() line inside the loop with the line below. Keep it indented.

    right() if step % 2 == 0 else left()

Save and run again. You should see three steps.

    * * *
        *
        * * *
            *
            * * *
                *
                *

## 4 · Explain your result

Add a comment to the Python file explaining why this path stays open. Which way did the turtle turn on step zero?
