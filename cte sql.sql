-- cte
use company_db;
with high_salary as(select*from employees where salary >70000)
select*from high_salary;

with avg_salary as(select avg(salary) as average_salary from employees)
select*from employees where salary>(select average_salary from avg_salary);

with dept_count as(select department_id,count(*)as total_employees from employees group by department_id)
select*from dept_count;

use college_db;
with high_scores as (select*from students where percentage>80)
select*from high_scores ;

with average_percentage as(select avg(percentage)as avg_percentage from students)
select*from students where percentage >(select avg_percentage from average_percentage);