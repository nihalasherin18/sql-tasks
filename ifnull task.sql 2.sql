use company_db;
use college_db;
-- 1. Display each student's first name and percentage, showing 0 where the percentage is not yet available.
SELECT first_name ,COALESCE (percentage, 0) AS percentage
FROM students;
-- 2. Display each enrollment ID and marks, showing the text "Result awaited" where the marks have not been entered.
SELECT enrollment_id,
       COALESCE(CAST(marks AS CHAR), 'Result awaited') AS marks
FROM enrollments;
-- 3. Display the average percentage of all students, and then the average percentage if students without a percentage are counted as 0. Use the headings Average and Average With Zeros.
SELECT AVG(percentage) AS Average,AVG(COALESCE(percentage, 0)) AS 'Average With Zeros' FROM students;

-- 4. Display each student's first name and the first phone number available from the mobile, home phone and guardian's phone, in that order, showing "No phone" if there is none.

SELECT first_name,COALESCE(mobile, home_phone, guardian_phone, 'No phone') AS phone_number FROM students;
-- 5. Display each student's first name and course ID, showing the text "Not enrolled" for students who are not enrolled in any course.

SELECT s.first_name,COALESCE(CAST(e.course_id AS CHAR), 'Not enrolled') AS course_id
FROM students s
LEFT JOIN enrollments e ON s.student_id = e.student_id;
-- 6. Display the first names of students who have no phone number at all.

SELECT first_name FROM students WHERE mobile IS NULL AND home_phone IS NULL AND guardian_phone IS NULL;


-- 7. For students who have a percentage, display the first name and a band: "Top" for 85 or more, "Mid" for 70 or more, and "Low" for the rest.

SELECT first_name,percentage,
	CASE
           WHEN percentage >= 85 THEN 'Top'
           WHEN percentage >= 70 THEN 'Mid'
           ELSE 'Low'
       END AS Band
FROM students
WHERE percentage IS NOT NULL;
-- 8. Display the number of students in each grade: "Distinction" for 75 or more, "First Class" for 60 or more, "Second Class" for the rest, and "Result awaited" for students without a percentage.

SELECT
    CASE
        WHEN percentage IS NULL THEN 'Result awaited'
        WHEN percentage >= 75 THEN 'Distinction'
        WHEN percentage >= 60 THEN 'First Class'
        ELSE 'Second Class'
    END AS Grade,
    COUNT(*) AS 'Number of Students'
FROM students
GROUP BY Grade;
-- 9. Display each enrollment ID and marks with a result: "Excellent" for 90 or more, "Good" for 75 or more, "Average" for the rest, and "Awaited" where the marks are missing.

SELECT enrollment_id,marks,
    CASE
        WHEN marks IS NULL THEN 'Awaited'
        WHEN marks >= 90 THEN 'Excellent'
        WHEN marks >= 75 THEN 'Good'
        ELSE 'Average'
    END AS Result
FROM enrollments;
-- 10. Display each student's first name and state: "Kerala" for Kochi, Thrissur, Kozhikode and Trivandrum, "Tamil Nadu" for Chennai, and "Karnataka" for Bengaluru.

SELECT first_name,city,
    CASE
        WHEN city IN ('Kochi', 'Thrissur', 'Kozhikode', 'Trivandrum')
            THEN 'Kerala'
        WHEN city = 'Chennai' THEN 'Tamil Nadu'
        WHEN city = 'Bengaluru' THEN 'Karnataka'
    END AS State
FROM students;
-- 11. Display each student's first name and a grade: "Distinction" for 75 or more, "First Class" for 60 or more, "Second Class" for the rest, and "Result awaited" for students without a percentage.

SELECT first_name,percentage,
    CASE
        WHEN percentage IS NULL THEN 'Result awaited'
        WHEN percentage >= 75 THEN 'Distinction'
        WHEN percentage >= 60 THEN 'First Class'
        ELSE 'Second Class'
    END AS Grade
FROM students;