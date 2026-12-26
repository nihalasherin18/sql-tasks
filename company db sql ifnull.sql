use company_db;
select first_name,salary,commission,
salary+commission as total_pay from employees;

select commission,ifnull(commission,0)from employees;

select first_name,salary,commission,
salary + ifnull(commission,0) as total_pay from employees;

select first_name,ifnull(manager_id,'no manager') as manager from employees;
select first_name,ifnull(department_id,'no id') from employees;

select first_name,coalesce(department_id,'no id') from employees;
select*from employees;
show tables;
select avg( ifnull(commission,0)) from employees;

select first_name,mobile,home_phone,office_phone,email from employees;

select first_name,mobile,home_phone, ifnull(mobile,home_phone) as contact from employees;

select first_name,mobile,home_phone,office_phone, coalesce(office_phone,mobile,home_phone,'no phone') as contact from employees;

select first_name,mobile,home_phone,office_phone, coalesce(office_phone,mobile,home_phone,'no phone') as soy from employees where coalesce(office_phone,mobile,home_phone,'no phone')='no phone';

-- inner query

select first_name,hire_date from employees where hire_date=(select min(hire_date)from employees);
select avg (salary)from employees;
select first_name,salary from employees where salary<=(select avg(salary)from employees);
select salary from employees where first_name='anita';
select first_name,salary from employees where salary>(select salary from employees where first_name='anita');
select department_id from employees where first_name='rohit';
select first_name,department_id from employees where department_id=(select department_id from employees where first_name='rohit');
select avg (salary)from employees;
select first_name,salary,salary-(select avg (salary)from employees)as difference from employees;
select*from monthly_sales;
select avg (amount)from monthly_sales;
select sale_month,amount from monthly_sales where amount>(select avg (amount)from monthly_sales);
select*from departments;
select*from employees;
select department_id from departments where location='kochi';
select first_name from employees where department_id in(10,60);









