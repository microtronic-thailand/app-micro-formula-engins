-- Create Customers Table
CREATE TABLE customers (
  id UUID DEFAULT gen_random_uuid() PRIMARY KEY,
  created_at TIMESTAMPTZ DEFAULT NOW(),
  updated_at TIMESTAMPTZ DEFAULT NOW(),
  
  name TEXT NOT NULL,
  tax_id TEXT,
  branch TEXT,
  address TEXT,
  email TEXT,
  phone TEXT,
  
  -- Metadata
  owner_id UUID REFERENCES auth.users(id)
);

-- Create Invoices Table
CREATE TABLE invoices (
  id UUID DEFAULT gen_random_uuid() PRIMARY KEY,
  created_at TIMESTAMPTZ DEFAULT NOW(),
  updated_at TIMESTAMPTZ DEFAULT NOW(),
  
  number TEXT NOT NULL,
  date DATE NOT NULL,
  due_date DATE NOT NULL,
  status TEXT NOT NULL DEFAULT 'draft', -- draft, issued, paid, overdue, cancelled
  notes TEXT,
  
  -- Customer Snapshot (เก็บข้อมูลลูกค้า ณ วันที่ออกบิล เผื่อลูกค้าเปลี่ยนชื่อ/ที่อยู่)
  customer_id UUID REFERENCES customers(id),
  customer_name TEXT NOT NULL,
  customer_address TEXT,
  customer_tax_id TEXT,
  
  -- Totals
  subtotal NUMERIC(15, 2) NOT NULL DEFAULT 0,
  discount_total NUMERIC(15, 2) NOT NULL DEFAULT 0,
  vat_total NUMERIC(15, 2) NOT NULL DEFAULT 0,
  grand_total NUMERIC(15, 2) NOT NULL DEFAULT 0,
  wht_total NUMERIC(15, 2) DEFAULT 0,
  
  owner_id UUID REFERENCES auth.users(id)
);

-- Create Invoice Items Table
CREATE TABLE invoice_items (
  id UUID DEFAULT gen_random_uuid() PRIMARY KEY,
  invoice_id UUID REFERENCES invoices(id) ON DELETE CASCADE,
  
  description TEXT NOT NULL,
  quantity NUMERIC(15, 2) NOT NULL DEFAULT 1,
  price NUMERIC(15, 2) NOT NULL DEFAULT 0,
  discount NUMERIC(15, 2) DEFAULT 0,
  vat_rate NUMERIC(5, 2) DEFAULT 7,
  
  total NUMERIC(15, 2) GENERATED ALWAYS AS ((quantity * price) - discount) STORED
);

-- Enable Row Level Security (RLS)
ALTER TABLE customers ENABLE ROW LEVEL SECURITY;
ALTER TABLE invoices ENABLE ROW LEVEL SECURITY;
ALTER TABLE invoice_items ENABLE ROW LEVEL SECURITY;

-- Create Policies (ให้ User เห็นเฉพาะข้อมูลที่ตัวเองสร้าง)
CREATE POLICY "Users can view their own customers" ON customers FOR SELECT USING (auth.uid() = owner_id);
CREATE POLICY "Users can insert their own customers" ON customers FOR INSERT WITH CHECK (auth.uid() = owner_id);
CREATE POLICY "Users can update their own customers" ON customers FOR UPDATE USING (auth.uid() = owner_id);

CREATE POLICY "Users can view their own invoices" ON invoices FOR SELECT USING (auth.uid() = owner_id);
CREATE POLICY "Users can insert their own invoices" ON invoices FOR INSERT WITH CHECK (auth.uid() = owner_id);
CREATE POLICY "Users can update their own invoices" ON invoices FOR UPDATE USING (auth.uid() = owner_id);

CREATE POLICY "Users can manage items of their invoices" ON invoice_items FOR ALL USING (
  EXISTS (SELECT 1 FROM invoices WHERE id = invoice_items.invoice_id AND owner_id = auth.uid())
);

-- Create Indexes for performance
CREATE INDEX idx_invoices_customer_id ON invoices(customer_id);
CREATE INDEX idx_invoices_owner_id ON invoices(owner_id);
CREATE INDEX idx_customers_owner_id ON customers(owner_id);
-- Create Quotations Table
CREATE TABLE IF NOT EXISTS quotations (
  id UUID DEFAULT gen_random_uuid() PRIMARY KEY,
  created_at TIMESTAMPTZ DEFAULT NOW(),
  updated_at TIMESTAMPTZ DEFAULT NOW(),
  
  number TEXT NOT NULL,
  date DATE NOT NULL,
  due_date DATE NOT NULL,
  status TEXT NOT NULL DEFAULT 'draft', -- draft, sent, accepted, rejected, invoiced, expired
  notes TEXT,
  
  -- Customer Snapshot
  customer_id UUID REFERENCES customers(id),
  customer_name TEXT NOT NULL,
  customer_address TEXT,
  customer_tax_id TEXT,
  
  -- Totals
  subtotal NUMERIC(15, 2) NOT NULL DEFAULT 0,
  discount_total NUMERIC(15, 2) NOT NULL DEFAULT 0,
  vat_total NUMERIC(15, 2) NOT NULL DEFAULT 0,
  grand_total NUMERIC(15, 2) NOT NULL DEFAULT 0,
  
  owner_id UUID REFERENCES auth.users(id) DEFAULT auth.uid()
);

-- Create Quotation Items Table
CREATE TABLE IF NOT EXISTS quotation_items (
  id UUID DEFAULT gen_random_uuid() PRIMARY KEY,
  quotation_id UUID REFERENCES quotations(id) ON DELETE CASCADE,
  
  description TEXT NOT NULL,
  quantity NUMERIC(15, 2) NOT NULL DEFAULT 1,
  price NUMERIC(15, 2) NOT NULL DEFAULT 0,
  discount NUMERIC(15, 2) DEFAULT 0,
  vat_rate NUMERIC(5, 2) DEFAULT 7
);

-- Enable RLS
ALTER TABLE quotations ENABLE ROW LEVEL SECURITY;
ALTER TABLE quotation_items ENABLE ROW LEVEL SECURITY;

-- Policies
CREATE POLICY "Users can manage their own quotations" ON quotations FOR ALL USING (auth.uid() = owner_id);

CREATE POLICY "Users can manage items of their quotations" ON quotation_items FOR ALL USING (
  EXISTS (SELECT 1 FROM quotations WHERE id = quotation_items.quotation_id AND owner_id = auth.uid())
);

-- Indexes
CREATE INDEX IF NOT EXISTS idx_quotations_customer_id ON quotations(customer_id);
CREATE INDEX IF NOT EXISTS idx_quotations_owner_id ON quotations(owner_id);
-- Add quotation_id to invoices
ALTER TABLE invoices ADD COLUMN IF NOT EXISTS quotation_id UUID REFERENCES quotations(id);
-- Ensure products table has stock columns
ALTER TABLE products ADD COLUMN IF NOT EXISTS stock_quantity NUMERIC DEFAULT 0;
ALTER TABLE products ADD COLUMN IF NOT EXISTS min_stock_level NUMERIC DEFAULT 0;

-- Stock Movements Table (History)
CREATE TABLE IF NOT EXISTS stock_movements (
    id UUID DEFAULT gen_random_uuid() PRIMARY KEY,
    created_at TIMESTAMPTZ DEFAULT NOW(),
    product_id UUID REFERENCES products(id) ON DELETE CASCADE,
    type TEXT NOT NULL, -- 'in' (purchase/return), 'out' (sale), 'adjustment'
    quantity NUMERIC NOT NULL,
    reference_id UUID, -- invoice_id or other transaction id
    notes TEXT,
    owner_id UUID REFERENCES auth.users(id) DEFAULT auth.uid()
);

-- RLS
ALTER TABLE stock_movements ENABLE ROW LEVEL SECURITY;
CREATE POLICY "Users can manage their own stock movements" ON stock_movements FOR ALL USING (auth.uid() = owner_id);

-- Indexes
CREATE INDEX IF NOT EXISTS idx_stock_movements_product_id ON stock_movements(product_id);
CREATE INDEX IF NOT EXISTS idx_stock_movements_owner_id ON stock_movements(owner_id);

-- RPC for atomic stock updates
CREATE OR REPLACE FUNCTION increment_stock(row_id UUID, count NUMERIC)
RETURNS VOID AS $$
BEGIN
  UPDATE products
  SET stock_quantity = stock_quantity + count
  WHERE id = row_id;
END;
$$ LANGUAGE plpgsql;
-- Add product_id to invoice_items and quotation_items
ALTER TABLE invoice_items ADD COLUMN IF NOT EXISTS product_id UUID REFERENCES products(id);
ALTER TABLE quotation_items ADD COLUMN IF NOT EXISTS product_id UUID REFERENCES products(id);

-- Update RLS or Indexes if needed
CREATE INDEX IF NOT EXISTS idx_invoice_items_product_id ON invoice_items(product_id);
CREATE INDEX IF NOT EXISTS idx_quotation_items_product_id ON quotation_items(product_id);
-- Create User Role Enum
DO $$ 
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_type WHERE typname = 'user_role') THEN
        CREATE TYPE user_role AS ENUM ('user', 'admin', 'super_admin');
    END IF;
END $$;

-- Create Profiles Table
CREATE TABLE IF NOT EXISTS public.profiles (
    id UUID REFERENCES auth.users(id) ON DELETE CASCADE PRIMARY KEY,
    email TEXT UNIQUE NOT NULL,
    role user_role DEFAULT 'user' NOT NULL,
    created_at TIMESTAMPTZ DEFAULT NOW() NOT NULL,
    updated_at TIMESTAMPTZ DEFAULT NOW() NOT NULL
);

-- Enable RLS
ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;

-- Policies for profiles
CREATE POLICY "Public profiles are viewable by everyone" 
ON public.profiles FOR SELECT USING (true);

CREATE POLICY "Users can update their own profiles" 
ON public.profiles FOR UPDATE USING (auth.uid() = id);

-- Super Admin Policy: Only super_admin can change roles
CREATE POLICY "Only super_admin can update roles"
ON public.profiles FOR UPDATE
USING (
    EXISTS (
        SELECT 1 FROM public.profiles 
        WHERE id = auth.uid() AND role = 'super_admin'
    )
);

-- Trigger to create profile on signup
CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS TRIGGER AS $$
BEGIN
    INSERT INTO public.profiles (id, email, role)
    VALUES (
        new.id, 
        new.email, 
        CASE 
            WHEN (SELECT COUNT(*) FROM public.profiles) = 0 THEN 'super_admin'::user_role
            ELSE 'user'::user_role
        END
    );
    RETURN NEW;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

DROP TRIGGER IF EXISTS on_auth_user_created ON auth.users;
CREATE TRIGGER on_auth_user_created
    AFTER INSERT ON auth.users
    FOR EACH ROW EXECUTE FUNCTION public.handle_new_user();

-- Prevent deletion of super_admin (trigger on profiles)
CREATE OR REPLACE FUNCTION public.prevent_super_admin_deletion()
RETURNS TRIGGER AS $$
BEGIN
    IF OLD.role = 'super_admin' THEN
        RAISE EXCEPTION 'Cannot delete a Super Admin user.';
    END IF;
    RETURN OLD;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER tr_prevent_super_admin_deletion
    BEFORE DELETE ON public.profiles
    FOR EACH ROW EXECUTE FUNCTION public.prevent_super_admin_deletion();
-- Helper function to check if user is admin or super_admin
CREATE OR REPLACE FUNCTION public.is_admin()
RETURNS BOOLEAN AS $$
BEGIN
    RETURN EXISTS (
        SELECT 1 FROM public.profiles 
        WHERE id = auth.uid() AND role IN ('admin', 'super_admin')
    );
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- Update Customers Policies
DROP POLICY IF EXISTS "Users can view their own customers" ON customers;
CREATE POLICY "Users can view customers" ON customers FOR SELECT 
USING (auth.uid() = owner_id OR public.is_admin());

DROP POLICY IF EXISTS "Users can update their own customers" ON customers;
CREATE POLICY "Users can update customers" ON customers FOR UPDATE 
USING (auth.uid() = owner_id OR public.is_admin());

-- Update Invoices Policies
DROP POLICY IF EXISTS "Users can view their own invoices" ON invoices;
CREATE POLICY "Users can view invoices" ON invoices FOR SELECT 
USING (auth.uid() = owner_id OR public.is_admin());

DROP POLICY IF EXISTS "Users can update their own invoices" ON invoices;
CREATE POLICY "Users can update invoices" ON invoices FOR UPDATE 
USING (auth.uid() = owner_id OR public.is_admin());

-- Update Expenses Policies
DROP POLICY IF EXISTS "Users can manage their own expenses" ON expenses;
CREATE POLICY "Users can view expenses" ON expenses FOR SELECT 
USING (auth.uid() = owner_id OR public.is_admin());
CREATE POLICY "Users can manage expenses" ON expenses FOR ALL 
USING (auth.uid() = owner_id OR public.is_admin());

-- Update Quotations Policies
DROP POLICY IF EXISTS "Users can manage their own quotations" ON quotations;
CREATE POLICY "Users can view quotations" ON quotations FOR SELECT 
USING (auth.uid() = owner_id OR public.is_admin());
CREATE POLICY "Users can manage quotations" ON quotations FOR ALL 
USING (auth.uid() = owner_id OR public.is_admin());

-- Update Products Policies (Everyone can view, admins can manage)
DROP POLICY IF EXISTS "Anyone can view products" ON products;
CREATE POLICY "Anyone can view products" ON products FOR SELECT USING (true);

DROP POLICY IF EXISTS "Admins can manage products" ON products;
CREATE POLICY "Admins can manage products" ON products FOR ALL 
USING (public.is_admin());
-- Migration for System Settings, Announcements and Points System

-- 1. System Settings Table
CREATE TABLE IF NOT EXISTS public.settings (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    key TEXT UNIQUE NOT NULL,
    value TEXT,
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT timezone('utc'::text, now()) NOT NULL
);

-- Enable RLS for settings
ALTER TABLE public.settings ENABLE ROW LEVEL SECURITY;

-- Allow everyone to read settings
DROP POLICY IF EXISTS "Allow public read settings" ON public.settings;
CREATE POLICY "Allow public read settings" ON public.settings
    FOR SELECT USING (true);

-- Only super_admin can update settings
DROP POLICY IF EXISTS "Allow super_admin to update settings" ON public.settings;
CREATE POLICY "Allow super_admin to update settings" ON public.settings
    FOR ALL USING (
        EXISTS (
            SELECT 1 FROM public.profiles
            WHERE profiles.id = auth.uid() AND profiles.role = 'super_admin'
        )
    );

-- 2. Announcements Table
CREATE TABLE IF NOT EXISTS public.announcements (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    title TEXT NOT NULL,
    content TEXT NOT NULL,
    is_active BOOLEAN DEFAULT true,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT timezone('utc'::text, now()) NOT NULL,
    author_id UUID REFERENCES auth.users(id)
);

-- Enable RLS for appointments
ALTER TABLE public.announcements ENABLE ROW LEVEL SECURITY;

-- Allow everyone to read active announcements
DROP POLICY IF EXISTS "Allow public read active announcements" ON public.announcements;
CREATE POLICY "Allow public read active announcements" ON public.announcements
    FOR SELECT USING (is_active = true);

-- Only super_admin can manage announcements
DROP POLICY IF EXISTS "Allow super_admin to manage announcements" ON public.announcements;
CREATE POLICY "Allow super_admin to manage announcements" ON public.announcements
    FOR ALL USING (
        EXISTS (
            SELECT 1 FROM public.profiles
            WHERE profiles.id = auth.uid() AND profiles.role = 'super_admin'
        )
    );

-- 3. Update Profiles for Points System (Surprise Gimmick)
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS points INTEGER DEFAULT 0;
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS last_activity_at TIMESTAMP WITH TIME ZONE DEFAULT timezone('utc'::text, now());

-- Initial settings data
INSERT INTO public.settings (key, value) VALUES 
('company_name', 'Microtronic Account'),
('company_logo_url', '')
ON CONFLICT (key) DO NOTHING;
-- Add must_change_password column
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS must_change_password BOOLEAN DEFAULT false;

-- Create increment_points function if not exists
CREATE OR REPLACE FUNCTION public.increment_points(row_id UUID, amount INTEGER)
RETURNS VOID AS $$
BEGIN
    UPDATE public.profiles
    SET points = points + amount
    WHERE id = row_id;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;
