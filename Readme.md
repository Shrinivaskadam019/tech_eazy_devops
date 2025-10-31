# Techeazy DevOps Assignment – Option A (Spring MVC on AWS EC2)

## 📌 Steps Followed
1. Created an IAM user with **AdministratorAccess**.
2. Configured AWS CLI on local machine with `aws configure`.
3. Generated a new EC2 key pair (`techeazy-key.pem`).
4. Created a Security Group (`techeazy-sg`) with:
   - Port 22 (SSH) open
   - Port 80 (HTTP) open
5. Launched EC2 instance (`t2.micro`) with:
   - Ubuntu 22.04
   - Security Group attached
   - Key pair used
6. Installed Java and Maven inside EC2.
7. Cloned/built the Spring MVC app using Maven.
8. Built JAR file: `hellomvc-0.0.1-SNAPSHOT.jar`.
9. Created **systemd service** (`techeazy.service`) to auto-start app on boot.
10. Verified app via `curl` and browser.

# Application returned:
<h1>Hello from Spring MVC!</h1>

Accessed app via browser:
http://15.206.172.56/hello

✅ Validation

EC2 instance is running in AWS.

Application accessible in browser at /hello.

Response shows Spring MVC HTML page.