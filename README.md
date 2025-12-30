# ⚙️ MicroAccount Engines & Infrastructure

หน้านี้รวบรวมข้อมูลการติดตั้งฐานข้อมูลและการจัดการระบบหลังบ้านสำหรับ Micro Account

## 🐳 Docker Compose Setup
ระบบเตรียม Docker Compose สำหรับรัน PostgreSQL และ pgAdmin ไว้ให้แล้ว:
1. ติดตั้ง Docker Desktop
2. รันคำสั่ง `docker-compose up -d`
3. เข้าจัดการ DB ผ่าน `http://localhost:5050` (pgAdmin)

---

## 💻 กรณี Windows ใช้ Docker ไม่ได้ (Alternatives)
หากเครื่องของคุณไม่สามารถใช้งาน Docker ได้ แนะนำให้ติดตั้งซอฟต์แวร์เหล่านี้โดยตรง:
1. **PostgreSQL Standalone**: ดาวน์โหลดไฟล์ติดตั้ง `.exe` จาก [postgresql.org](https://www.postgresql.org/download/windows/) เพื่อรัน DB บนเครื่องโดยตรง
2. **DBeaver / pgAdmin Standalone**: เพื่อใช้จัดการฐานข้อมูลแทนการรันผ่าน Container

---

## 🔄 กลยุทธ์การซิงค์ข้อมูล (Data Sync Strategy)
เพื่อให้ระบบทำงานได้แม้สัญญานอินเทอร์เน็ตขาดหาย (Offline First):

### 1. การเก็บข้อมูลฝั่ง Client
- ใช้ **IndexedDB** หรือ **LocalStorage** ในเครื่องลูกค้าเพื่อบันทึกข้อมูลทันทีที่คีย์ (ไม่ต้องรอเน็ต)
- ข้อมูลที่ถูกบันทึกใหม่จะถูกสถานะเป็น `pending_sync: true`

### 2. กระบวนการซิงค์ (Background Sync)
- ระบบจะใช้ **Web Worker** หรือ **Service Worker** ตรวจสอบสถานะการเชื่อมต่อ (`navigator.onLine`)
- เมื่อเน็ตกลับมาใช้งานได้ Worker จะส่งข้อมูลที่มีสถานะ `pending_sync` ขึ้นไปยังฐานข้อมูลหลัก (Local DB / Cloud DB)
- มีระบบ **Conflict Resolution** เพื่อตรวจสอบรายการที่ซ้ำซ้อนกัน

### 3. ผลลัพธ์
- ลูกค้าออกบิลได้ทันทีแม้ไม่มีเน็ต
- ข้อมูลไม่สูญหายและมีความเสถียรสูงสุด
