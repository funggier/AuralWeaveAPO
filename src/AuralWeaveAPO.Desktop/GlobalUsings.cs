// Keep WinForms dependencies confined to SystemTrayIcon. All other files use WPF.
// Enabling <UseWindowsForms> otherwise globally imports WinForms controls and
// creates ambiguity with WPF Button, Application, MessageBox, Panel, etc.
global using System;
global using System.Collections.Generic;
global using System.Linq;
global using System.Threading;
global using System.Threading.Tasks;
